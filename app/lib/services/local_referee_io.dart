import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../model/game_kind.dart';
import '../session/session.dart';
import '../session/session_controller.dart';
import 'lan.dart';
import 'local_referee_types.dart';

LocalRefereeService createLocalRefereeService(SessionController controller) =>
    IoLocalRefereeService(controller);

/// Serves the browser referee from this phone.
///
/// `GET /` is the referee page (assets/referee/web/), and `/ws` is its live
/// connection. The page sends `hello`, `ping`, `away` and `action` messages;
/// the host answers with `state` snapshots, `result`s for actions, `pong`s,
/// and `ended` when the referee game is over. One referee at a time: a new
/// page replaces the previous one, so a reloaded page simply takes over.
///
/// There is no pairing secret: anyone on the same private network who opens
/// the address can referee. The host remains authoritative for every card,
/// deadline and score.
class IoLocalRefereeService extends LocalRefereeService {
  IoLocalRefereeService(
    super.controller, {
    AssetBundle? bundle,
    this.loopbackForTesting = false,
    this.preferredPorts = const [8095, 8096, 8097, 8098],
    this.heartbeatTimeout = const Duration(milliseconds: 4500),
  }) : _bundle = bundle ?? rootBundle;

  /// Bumped when the page and host stop understanding each other; an older
  /// page that says hello with another version is told to reload.
  static const protocolVersion = 1;
  static const _maxMessageLength = 4096;
  static const _maxProcessedActions = 512;

  final AssetBundle _bundle;
  final bool loopbackForTesting;
  final List<int> preferredPorts;
  final Duration heartbeatTimeout;

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _serverSub;
  StreamSubscription<List<ConnectivityResult>>? _networkSub;
  bool _serverDead = false;
  String? _host;
  int? _port;
  Future<void>? _starting;

  WebSocket? _peer;
  StreamSubscription<dynamic>? _peerSub;
  bool _ready = false;
  int _lastSeenMs = 0;

  Timer? _monitor;
  int _ticks = 0;
  Session? _hostSession;
  bool _hosting = false;
  bool _correctionRequested = false;
  bool _inBackground = false;
  bool _disposed = false;
  int _generation = 0;
  RefereeConnectionStatus _status = RefereeConnectionStatus.idle;
  String? _error;
  final _processed = <String, Map<String, dynamic>>{}; // insertion-ordered
  final _assets = <String, Uint8List>{};

  @override
  bool get supported => Platform.isAndroid || Platform.isIOS;
  @override
  bool get hosting => _hosting;
  @override
  bool get isHostConnected =>
      _hosting &&
      _ready &&
      controller.refereeReady &&
      _status == RefereeConnectionStatus.connected;
  @override
  bool get correctionRequested => _correctionRequested;
  @override
  RefereeConnectionStatus get status => _status;
  @override
  String? get url => _hosting && _host != null && _port != null
      ? 'http://$_host:$_port/'
      : null;
  @override
  String? get connectionError => _error;

  @visibleForTesting
  int? get port => _port;

  // ------------------------------------------------------------- lifecycle

  @override
  Future<void> startHost() {
    final session = controller.session;
    if (session == null ||
        session.config.mode != PlayMode.referee ||
        (session.game != GameKind.sprint &&
            session.game != GameKind.forbidden)) {
      return Future.error(
        StateError('Start a Sprint or Tabuu game in Referee mode first.'),
      );
    }
    if (_hosting &&
        identical(session, _hostSession) &&
        _server != null &&
        !_serverDead) {
      return Future.value();
    }
    return _starting ??= _start(session).whenComplete(() => _starting = null);
  }

  Future<void> _start(Session session) async {
    if (_hosting || _server != null) await stop();
    final generation = ++_generation;
    _error = null;
    try {
      _host = loopbackForTesting
          ? InternetAddress.loopbackIPv4.address
          : await localNetworkAddress();
      await _bind();
    } catch (e) {
      await _closeServer();
      _error = e is SocketException
          ? e.message
          : 'Could not start the referee server ($e).';
      _notify();
      rethrow;
    }
    if (generation != _generation) {
      await _closeServer();
      throw StateError('Hosting was cancelled.');
    }
    _hosting = true;
    _hostSession = session;
    _correctionRequested = false;
    _processed.clear();
    controller.setRefereeConnectionReady(false);
    controller.addListener(_onControllerChanged);
    _monitor = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (generation == _generation) _tick();
    });
    if (!loopbackForTesting) {
      try {
        _networkSub = Connectivity().onConnectivityChanged.listen(
          (_) => unawaited(_refreshAddress()),
          onError: (Object _) {},
        );
      } catch (_) {
        // A convenience: the address is refreshed on resume as well.
      }
    }
    _setStatus(RefereeConnectionStatus.waiting);
  }

  Future<void> _bind() async {
    final address = loopbackForTesting
        ? InternetAddress.loopbackIPv4
        : InternetAddress.anyIPv4;
    // Keep the same port across restarts so an open referee page reconnects
    // by itself, including to the next referee game.
    final ports = [?_port, ...preferredPorts, 0];
    HttpServer? server;
    for (final p in ports) {
      try {
        server = await HttpServer.bind(address, p);
        break;
      } on SocketException {
        if (p == 0) rethrow;
      }
    }
    _server = server!;
    _port = server.port;
    _serverDead = false;
    server.idleTimeout = const Duration(seconds: 30);
    _serverSub = server.listen(
      (request) => unawaited(_handle(request)),
      onError: (Object _) => _serverDead = true,
      onDone: () => _serverDead = true,
    );
  }

  Future<void> _closeServer() async {
    await _serverSub?.cancel();
    _serverSub = null;
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  @override
  Future<void> stop() async {
    _generation++;
    final wasActive = _hosting || _server != null || _peer != null;
    _hosting = false;
    controller.removeListener(_onControllerChanged);
    _monitor?.cancel();
    _monitor = null;
    await _networkSub?.cancel();
    _networkSub = null;
    _dropPeer(WebSocketStatus.goingAway, 'Referee game ended', notify: false);
    await _closeServer();
    _hostSession = null;
    _processed.clear();
    _correctionRequested = false;
    _inBackground = false;
    controller.resolveRefereeCorrection();
    controller.setRefereeConnectionReady(false);
    _status = RefereeConnectionStatus.idle;
    if (wasActive) _error = null;
    _notify();
  }

  @override
  Future<void> takeOverClassic() async {
    _send({'type': 'ended', 'reason': 'classic'});
    await stop();
    controller.switchToClassic();
    if (controller.session?.turn?.paused == true) controller.resume();
  }

  @override
  void acknowledgeCorrection() {
    if (!_hosting) return;
    _correctionRequested = false;
    controller.resolveRefereeCorrection();
    _sendState();
    _notify();
  }

  @override
  void pauseForBackground() {
    _inBackground = true;
    final session = controller.session;
    if (session?.config.mode == PlayMode.referee &&
        session?.phase == Phase.playing &&
        session?.turn?.deadlineMs != null) {
      controller.pause();
    }
    _send({'type': 'hostAway'});
  }

  @override
  Future<void> resumeFromBackground() async {
    _inBackground = false;
    if (!_hosting) return;
    if (_serverDead || _server == null) {
      await _closeServer();
      try {
        await _bind();
      } catch (e) {
        _error = 'The referee server stopped while Game Night was closed.';
        _notify();
        return;
      }
    }
    await _refreshAddress();
    _sendState();
  }

  Future<void> _refreshAddress() async {
    if (loopbackForTesting || !_hosting) return;
    try {
      final host = await localNetworkAddress();
      if (host != _host) {
        _host = host;
        _error = null;
        _notify();
      }
    } on SocketException catch (e) {
      _error = e.message;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(stop());
    super.dispose();
  }

  // ------------------------------------------------------------------- http

  static const _pageFiles = {
    '/': 'assets/referee/web/index.html',
    '/index.html': 'assets/referee/web/index.html',
    '/referee.js': 'assets/referee/web/referee.js',
    '/referee.css': 'assets/referee/web/referee.css',
    '/fonts/BricolageGrotesque-ExtraBold.ttf':
        'assets/fonts/BricolageGrotesque-ExtraBold.ttf',
    '/fonts/Inter-SemiBold.ttf': 'assets/fonts/Inter-SemiBold.ttf',
    '/fonts/Inter-Bold.ttf': 'assets/fonts/Inter-Bold.ttf',
    '/fonts/Inter-ExtraBold.ttf': 'assets/fonts/Inter-ExtraBold.ttf',
  };

  Future<void> _handle(HttpRequest request) async {
    final res = request.response;
    final remote = request.connectionInfo?.remoteAddress;
    if (remote == null ||
        !(remote.isLoopback || isPrivateIPv4(remote.address))) {
      res.statusCode = HttpStatus.forbidden;
      await _close(res);
      return;
    }
    if (request.uri.path == '/ws') {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        res.statusCode = HttpStatus.badRequest;
        await _close(res);
        return;
      }
      try {
        _attach(await WebSocketTransformer.upgrade(request));
      } catch (_) {
        // The page went away mid-handshake; it retries.
      }
      return;
    }
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        res.statusCode = HttpStatus.methodNotAllowed;
        res.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
        return;
      }
      final asset = _pageFiles[request.uri.path];
      final bytes = asset == null ? null : await _load(asset);
      if (bytes == null) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      res.headers
        ..set('X-Content-Type-Options', 'nosniff')
        ..set(
          HttpHeaders.cacheControlHeader,
          asset!.endsWith('.ttf') ? 'max-age=86400' : 'no-cache',
        )
        ..contentType = _type(asset);
      res.contentLength = bytes.length;
      if (request.method == 'GET') res.add(bytes);
    } catch (_) {
      // The page went away mid-request; nothing to do.
    } finally {
      await _close(res);
    }
  }

  static Future<void> _close(HttpResponse res) async {
    try {
      await res.close();
    } catch (_) {}
  }

  Future<Uint8List?> _load(String asset) async {
    final hit = _assets[asset];
    if (hit != null) return hit;
    try {
      final data = await _bundle.load(asset);
      return _assets[asset] = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
    } catch (_) {
      return null;
    }
  }

  static ContentType _type(String path) {
    if (path.endsWith('.html')) return ContentType.html;
    if (path.endsWith('.js')) {
      return ContentType('text', 'javascript', charset: 'utf-8');
    }
    if (path.endsWith('.css')) {
      return ContentType('text', 'css', charset: 'utf-8');
    }
    if (path.endsWith('.ttf')) return ContentType('font', 'ttf');
    return ContentType.binary;
  }

  // ------------------------------------------------------------ the page

  void _attach(WebSocket socket) {
    if (!_hosting) {
      unawaited(_closeSocket(socket, WebSocketStatus.goingAway, 'Not hosting'));
      return;
    }
    // A newer page (reloaded tab, or another phone) takes over.
    if (_peer != null) {
      _send({'type': 'replaced'});
      _dropPeer(4000, 'Another referee page connected', notify: false);
    }
    _peer = socket;
    _ready = false;
    _lastSeenMs = DateTime.now().millisecondsSinceEpoch;
    _peerSub = socket.listen(
      (dynamic raw) => _onMessage(socket, raw),
      onDone: () => _peerGone(socket),
      onError: (Object _, StackTrace _) => _peerGone(socket),
      cancelOnError: true,
    );
  }

  void _onMessage(WebSocket socket, dynamic raw) {
    if (!identical(socket, _peer)) return;
    final message = _decode(raw);
    if (message == null) {
      _dropPeer(WebSocketStatus.invalidFramePayloadData, 'Invalid message');
      return;
    }
    _lastSeenMs = DateTime.now().millisecondsSinceEpoch;
    switch (message['type']) {
      case 'hello':
        if (message['v'] != protocolVersion) {
          _send({'type': 'reload'});
          _dropPeer(WebSocketStatus.policyViolation, 'Outdated page');
          return;
        }
        _ready = true;
        controller.setRefereeConnectionReady(true);
        controller.setRefereeCorrectionPending(_correctionRequested);
        _setStatus(RefereeConnectionStatus.connected);
        _sendState();
      case 'ping':
        _send({'type': 'pong', 'seq': message['seq']});
      case 'away':
        // The referee's page was hidden (screen off, switched apps).
        _ready = false;
        _pauseLiveTurn();
        controller.setRefereeConnectionReady(false);
        _setStatus(
          RefereeConnectionStatus.disconnected,
          error: 'The referee page is hidden. The turn is paused.',
        );
      case 'action':
        _send(_action(message));
      default:
        _send({'type': 'error', 'reason': 'unknown_message'});
    }
  }

  void _peerGone(WebSocket socket) {
    if (!identical(socket, _peer)) return;
    _peer = null;
    _peerSub = null;
    _ready = false;
    if (!_hosting) return;
    _pauseLiveTurn();
    controller.setRefereeConnectionReady(false);
    _setStatus(
      RefereeConnectionStatus.disconnected,
      error: 'The referee disconnected. The turn is paused.',
    );
  }

  /// Closes the current page connection, if any.
  void _dropPeer(int code, String reason, {bool notify = true}) {
    final socket = _peer;
    if (socket == null) return;
    if (notify) {
      _peerGone(socket);
    } else {
      _peer = null;
      _ready = false;
    }
    unawaited(_peerSub?.cancel());
    _peerSub = null;
    unawaited(_closeSocket(socket, code, reason));
  }

  void _pauseLiveTurn() {
    final session = controller.session;
    if (session != null &&
        session.phase == Phase.playing &&
        session.turn?.deadlineMs != null) {
      controller.pause();
    }
  }

  void _tick() {
    final peer = _peer;
    if (peer == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSeenMs > heartbeatTimeout.inMilliseconds) {
      _dropPeer(WebSocketStatus.goingAway, 'Heartbeat expired');
      return;
    }
    // Resync the clock once a second while a turn runs.
    if ((++_ticks).isEven &&
        _ready &&
        !_inBackground &&
        controller.session?.phase == Phase.playing) {
      _sendState();
    }
  }

  void _onControllerChanged() {
    final session = controller.session;
    final over =
        session == null ||
        !identical(session, _hostSession) ||
        session.phase == Phase.gameResults ||
        session.config.mode == PlayMode.classic;
    if (over) {
      if (session != null && identical(session, _hostSession)) _sendState();
      _send({
        'type': 'ended',
        'reason': session?.config.mode == PlayMode.classic ? 'classic' : 'over',
      });
      final generation = _generation;
      Timer.run(() {
        if (generation == _generation) unawaited(stop());
      });
      return;
    }
    if (session.phase != Phase.turnReview && _correctionRequested) {
      _correctionRequested = false;
      controller.setRefereeCorrectionPending(false);
      _notify();
    }
    _sendState();
  }

  // ---------------------------------------------------------------- actions

  Map<String, dynamic> _action(Map<String, dynamic> message) {
    final id = message['id'];
    if (id is! String || id.isEmpty || id.length > 64) {
      return {'type': 'error', 'reason': 'invalid_message_id'};
    }
    // A page that resends after a dropped answer gets the same answer.
    final previous = _processed[id];
    if (previous != null) return previous;
    final reason = _apply(message);
    final result = <String, dynamic>{
      'type': 'result',
      'id': id,
      'accepted': reason == null,
      'reason': reason,
      'stateVersion': controller.session?.stateVersion ?? 0,
    };
    _processed[id] = result;
    if (_processed.length > _maxProcessedActions) {
      _processed.remove(_processed.keys.first);
    }
    return result;
  }

  /// Applies one referee action; returns why it was refused, or null.
  String? _apply(Map<String, dynamic> message) {
    final session = controller.session;
    final turn = session?.turn;
    final action = message['action'];
    final term = message['term'];
    final version = message['stateVersion'];
    final tabuuReview =
        session?.phase == Phase.turnReview &&
        session?.game == GameKind.forbidden;
    final expectedCardId = tabuuReview ? null : turn?.cardId;
    final expectedInstance = tabuuReview ? turn?.turnId : turn?.cardInstanceId;

    if (!_ready ||
        !controller.refereeReady ||
        session == null ||
        turn == null ||
        session.config.mode != PlayMode.referee ||
        version is! int ||
        version < 0 ||
        version > session.stateVersion ||
        message['turnId'] != turn.turnId ||
        message['cardId'] != expectedCardId ||
        message['cardInstanceId'] != expectedInstance) {
      return 'stale_state';
    }

    if (session.phase == Phase.turnReview) {
      if (action == 'request_correction') {
        _correctionRequested = true;
        controller.setRefereeCorrectionPending(true);
        _notify();
        _sendState();
        return null;
      }
      if (!_correctionRequested || term is! int) return 'action_not_allowed';
      final accepted = switch (action) {
        'review_term_correct' => controller.reviewSprintTerm(
          term,
          Outcome.correct,
        ),
        'review_term_pending' => controller.reviewSprintTerm(
          term,
          Outcome.pass,
        ),
        'review_term_disqualified' => controller.reviewSprintTerm(
          term,
          Outcome.disqualified,
        ),
        'review_tabuu_correct' => controller.reviewTabuuEvent(
          term,
          Outcome.correct,
        ),
        'review_tabuu_pass' => controller.reviewTabuuEvent(term, Outcome.pass),
        'review_tabuu_buzz' => controller.reviewTabuuEvent(
          term,
          Outcome.violation,
        ),
        _ => false,
      };
      return accepted ? null : 'action_not_allowed';
    }

    if (session.phase != Phase.playing ||
        turn.paused ||
        turn.deadlineMs == null ||
        controller.now() >= turn.deadlineMs!) {
      controller.tick();
      return 'turn_not_active';
    }
    switch (action) {
      case 'buzz':
        return session.game == GameKind.forbidden &&
                controller.markRefereeViolation('${message['cardInstanceId']}')
            ? null
            : 'stale_state';
      case 'mark_term_correct' || 'mark_term_pending' || 'disqualify_term':
        if (session.game != GameKind.sprint || term is! int) {
          return 'action_not_allowed';
        }
        return controller.setSprintTerm(
              term,
              '${message['cardInstanceId']}',
              correct: action == 'mark_term_correct',
              disqualified: action == 'disqualify_term',
            )
            ? null
            : 'stale_state';
      default:
        return 'action_not_allowed';
    }
  }

  // ------------------------------------------------------------------ state

  void _sendState() {
    final session = controller.session;
    if (_peer == null ||
        !_ready ||
        session == null ||
        !identical(session, _hostSession)) {
      return;
    }
    _send(stateFor(session));
  }

  /// The referee's view of [session]: the live card only while it is in
  /// play, never the queue.
  @visibleForTesting
  Map<String, dynamic> stateFor(Session session) {
    final turn = session.turn;
    final id = turn?.cardId;
    final library = controller.library;
    final tabuuReview =
        session.phase == Phase.turnReview && session.game == GameKind.forbidden;
    Map<String, dynamic>? card;
    if ((session.phase == Phase.playing ||
            (session.phase == Phase.turnReview &&
                session.game == GameKind.sprint)) &&
        id != null) {
      card = switch (session.game) {
        GameKind.sprint => {
          'terms': [
            for (final term in library.sprint[id]!.terms)
              {'text': term.text, 'context': term.context},
          ],
        },
        GameKind.forbidden => {
          'target': library.forbidden[id]!.target,
          'clues': library.forbidden[id]!.clues,
        },
        _ => null,
      };
    }
    final history = session.history.isEmpty ? null : session.history.last;
    final showReview =
        (session.phase == Phase.turnReview ||
            session.phase == Phase.turnResults) &&
        history != null;
    return {
      'type': 'state',
      'stateVersion': session.stateVersion,
      'game': session.game.name,
      'phase': session.phase.name,
      'round': session.round,
      'rounds': session.config.rounds,
      'teamIndex': session.teamIndex,
      'teams': [
        for (final team in session.teams)
          {'name': team.name, 'paletteIndex': team.paletteIndex},
      ],
      'scores': session.scores,
      'turnId': turn?.turnId,
      'cardId': tabuuReview ? null : id,
      'cardInstanceId': tabuuReview ? turn?.turnId : turn?.cardInstanceId,
      'remainingMs': controller.remainingMs(),
      'durationMs': controller.durationMs,
      'paused': turn?.paused ?? false,
      'marked': turn?.marked.toList() ?? const [],
      'disqualified': turn?.disqualified.toList() ?? const [],
      'card': card,
      'review': showReview
          ? {
              'points': history.points,
              'correct': history.count(Outcome.correct),
              'disqualified': history.count(Outcome.disqualified),
              'passed': history.count(Outcome.pass),
              'buzzed': history.count(Outcome.violation),
              'events': [
                for (final event in history.events)
                  {
                    'outcome': event.outcome.name,
                    'term': event.term,
                    'label': session.game == GameKind.forbidden
                        ? library.forbidden[event.cardId]!.target
                        : (event.term == null
                              ? ''
                              : library
                                    .sprint[event.cardId]!
                                    .terms[event.term!]
                                    .text),
                  },
              ],
            }
          : null,
      'correctionRequested': _correctionRequested,
      'hostAway': _inBackground,
    };
  }

  // ------------------------------------------------------------------ utils

  Map<String, dynamic>? _decode(dynamic raw) {
    if (raw is! String || raw.length > _maxMessageLength) return null;
    try {
      final value = jsonDecode(raw);
      return value is Map<String, dynamic> ? value : null;
    } on FormatException {
      return null;
    }
  }

  void _send(Map<String, dynamic> message) {
    final socket = _peer;
    if (socket == null || socket.readyState != WebSocket.open) return;
    try {
      socket.add(jsonEncode(message));
    } catch (_) {
      _peerGone(socket);
    }
  }

  Future<void> _closeSocket(WebSocket socket, int code, String reason) async {
    try {
      await socket.close(code, reason).timeout(const Duration(seconds: 1));
    } catch (_) {
      // Already closed, or the OS releases it.
    }
  }

  void _setStatus(RefereeConnectionStatus value, {String? error}) {
    _status = value;
    if (error != null) _error = error;
    if (value == RefereeConnectionStatus.connected ||
        value == RefereeConnectionStatus.waiting) {
      _error = null;
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }
}
