import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../quest/quest.dart';
import '../session/session_controller.dart';
import 'cast/cast.dart';
import 'cast/cast_discovery.dart';
import 'cast/cast_session_io.dart';
import 'lan.dart';
import 'quest_display.dart';

QuestDisplayService createQuestDisplayService(SessionController controller) =>
    IoQuestDisplayService(
      controller,
      // Google Cast needs the native discovery channels (mobile apps only)
      // and a receiver: our own registered one (CAST_APP_ID) or DashCast
      // opening this phone's browser display. See docs/cast-to-tv.md.
      castFactory:
          (Platform.isAndroid || Platform.isIOS) &&
              (castAppId.isNotEmpty || useDashCast)
          ? (display) => castAppId.isNotEmpty
                ? IoCastController(
                    feed: display.feed,
                    discovery: PlatformCastDiscovery(),
                    store: controller.store,
                  )
                : IoCastController(
                    feed: display.feed,
                    discovery: PlatformCastDiscovery(),
                    store: controller.store,
                    appId: dashCastAppId,
                    namespace: dashCastNamespace,
                    page: BrowserDisplayPage(display),
                  )
          : null,
    );

/// The browser display as the page DashCast opens on the TV. Starts the
/// display server on demand and stops it again only if it started it.
class BrowserDisplayPage implements CastPage {
  BrowserDisplayPage(this.display);
  final QuestDisplayService display;
  bool _started = false;

  @override
  Future<String> open() async {
    if (!display.enabled) {
      await display.start();
      _started = display.enabled;
    }
    final url = display.url;
    if (url == null) {
      throw StateError(
        display.error ?? 'Couldn’t start the quest map on this phone.',
      );
    }
    return url;
  }

  @override
  String? get url => display.url;

  @override
  Future<void> release() async {
    if (!_started) return;
    _started = false;
    if (display.enabled) await display.stop();
  }

  @override
  void addListener(VoidCallback listener) => display.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      display.removeListener(listener);
}

/// A small read-only HTTP server: the display page, the map art and one
/// long-poll endpoint (`/api/state?rev=N`) that answers as soon as the game
/// state differs from revision N, or after [holdFor] with the same state.
///
/// Long-polling over plain HTTP works on every smart-TV browser, survives
/// proxies and sleep, and makes reconnection trivial: a display that returns
/// just asks again and gets the current state.
class IoQuestDisplayService extends QuestDisplayService {
  IoQuestDisplayService(
    super.controller, {
    AssetBundle? bundle,
    this.loopbackForTesting = false,
    this.preferredPorts = const [8090, 8091, 8092, 8093],
    this.holdFor = const Duration(seconds: 25),
    super.feed,
    CastController Function(IoQuestDisplayService display)? castFactory,
  }) : _bundle = bundle ?? rootBundle {
    _cast = castFactory?.call(this);
  }

  final AssetBundle _bundle;
  final bool loopbackForTesting;
  final List<int> preferredPorts;
  final Duration holdFor;

  static const _viewerWindowMs = 35000;

  CastController? _cast;
  HttpServer? _server;
  StreamSubscription<HttpRequest>? _serverSub;
  StreamSubscription<List<ConnectivityResult>>? _networkSub;
  Timer? _sweep;
  bool _enabled = false;
  bool _starting = false;
  bool _serverDead = false;
  int? _port;
  String? _host;
  String? _error;
  int _viewers = 0;
  Completer<void> _changed = Completer<void>();
  final _seen = <String, int>{};
  final _assets = <String, (Uint8List, String)>{};
  final _etags = <String, String>{};
  final _pendingAssets = <String, Future<(Uint8List, String)?>>{};

  @override
  CastController? get cast => _cast;
  @override
  bool get supported => true;
  @override
  bool get enabled => _enabled;
  @override
  bool get starting => _starting;
  @override
  String? get url => _enabled && _host != null && _port != null
      ? 'http://$_host:$_port/'
      : null;
  @override
  String? get error => _error;
  @override
  int get viewers => _viewers;

  @visibleForTesting
  int? get port => _port;
  @visibleForTesting
  int get revision => feed.revision;

  @override
  Future<void> start() async {
    if (_enabled || _starting) return;
    _starting = true;
    _error = null;
    notifyListeners();
    try {
      _host = loopbackForTesting
          ? InternetAddress.loopbackIPv4.address
          : await localNetworkAddress();
      await _bind();
      _enabled = true;
      feed.retain();
      feed.addListener(_wake);
      _sweep = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _countViewers(),
      );
      if (!loopbackForTesting) {
        try {
          _networkSub = Connectivity().onConnectivityChanged.listen(
            (_) => unawaited(_refreshAddress()),
            onError: (Object _) {},
          );
        } catch (_) {
          // Connectivity updates are a convenience; the URL refreshes on resume.
        }
      }
    } catch (e) {
      _error = e is SocketException
          ? e.message
          : 'Could not start the display server ($e).';
      await _closeServer();
    } finally {
      _starting = false;
      notifyListeners();
    }
  }

  Future<void> _bind() async {
    final address = loopbackForTesting
        ? InternetAddress.loopbackIPv4
        : InternetAddress.anyIPv4;
    // Keep the same port across restarts so open displays reconnect by
    // themselves; fall back to any free port.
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
      (r) => unawaited(_handle(r)),
      onError: (Object _) => _serverDead = true,
      onDone: () => _serverDead = true,
    );
  }

  @override
  Future<void> stop() async {
    if (!_enabled && !_starting) return;
    _enabled = false;
    feed.removeListener(_wake);
    feed.release();
    _sweep?.cancel();
    _sweep = null;
    await _networkSub?.cancel();
    _networkSub = null;
    _seen.clear();
    _viewers = 0;
    _wake(); // release held polls; they answer "ended" below
    await _closeServer();
    notifyListeners();
  }

  Future<void> _closeServer() async {
    await _serverSub?.cancel();
    _serverSub = null;
    final s = _server;
    _server = null;
    if (s != null) {
      // Let released polls flush their "ended" answer before closing.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await s.close(force: true);
    }
  }

  @override
  Future<void> resumeFromBackground() async {
    unawaited(_cast?.resumeFromBackground());
    if (!_enabled) return;
    if (_serverDead || _server == null) {
      await _closeServer();
      try {
        await _bind();
      } catch (e) {
        _error = 'The display server stopped while Game Night was closed.';
        _enabled = false;
        feed.removeListener(_wake);
        feed.release();
        _sweep?.cancel();
        _sweep = null;
        notifyListeners();
        return;
      }
    }
    await _refreshAddress();
    _wake();
  }

  Future<void> _refreshAddress() async {
    if (loopbackForTesting || !_enabled) return;
    try {
      final host = await localNetworkAddress();
      if (host != _host) {
        _host = host;
        _error = null;
        notifyListeners();
      }
    } on SocketException catch (e) {
      _error = e.message;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _cast?.dispose();
    _cast = null;
    unawaited(stop());
    super.dispose();
  }

  // ------------------------------------------------------------------ state

  /// Answers held polls (on a feed change, or when the server stops).
  void _wake() {
    final c = _changed;
    _changed = Completer<void>();
    if (!c.isCompleted) c.complete();
  }

  void _countViewers() {
    final cutoff = DateTime.now().millisecondsSinceEpoch - _viewerWindowMs;
    _seen.removeWhere((_, t) => t < cutoff);
    if (_seen.length != _viewers) {
      _viewers = _seen.length;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------------- http

  static final _mapFile = RegExp(
    r'^[a-z]{1,24}(@2x|-thumb)?\.(webp|route\.json)$',
  );
  static const _webFiles = {
    '/': 'index.html',
    '/index.html': 'index.html',
    '/board.js': 'board.js',
    '/scoreboard.js': 'scoreboard.js',
    '/headrush.js': 'headrush.js',
    '/display.js': 'display.js',
    '/display.css': 'display.css',
    '/fonts/Cinzel.ttf': 'fonts/Cinzel.ttf',
  };

  /// The app's own fonts, for the Head Rush arena.
  static const _appFonts = {
    '/fonts/BricolageGrotesque-ExtraBold.ttf',
    '/fonts/Inter-Bold.ttf',
  };

  Future<void> _handle(HttpRequest request) async {
    final res = request.response;
    try {
      final remote = request.connectionInfo?.remoteAddress;
      if (remote == null ||
          !(remote.isLoopback || isPrivateIPv4(remote.address))) {
        res.statusCode = HttpStatus.forbidden;
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        res.statusCode = HttpStatus.methodNotAllowed;
        res.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
        return;
      }
      res.headers.set('X-Content-Type-Options', 'nosniff');
      final path = request.uri.path;
      if (path == '/api/state') {
        await _serveState(request);
        return;
      }
      String? asset;
      if (_webFiles.containsKey(path)) {
        asset = 'assets/quest/web/${_webFiles[path]}';
      } else if (_appFonts.contains(path)) {
        asset = 'assets$path';
      } else if (path == '/maps.json') {
        asset = QuestCatalog.path;
      } else if (path.startsWith('/maps/') &&
          _mapFile.hasMatch(path.substring(6))) {
        asset = 'assets/quest/maps/${path.substring(6)}';
      }
      if (asset == null) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      // Displays revalidate every file, so a new app build's art is picked
      // up; unchanged files cost one 304.
      res.headers
        ..set(HttpHeaders.cacheControlHeader, 'no-cache')
        ..contentType = _type(asset);
      final known = _etags[asset];
      if (known != null &&
          request.headers.value(HttpHeaders.ifNoneMatchHeader) == known) {
        res.headers.set(HttpHeaders.etagHeader, known);
        res.statusCode = HttpStatus.notModified;
        return;
      }
      final file = await _load(asset);
      if (file == null) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      final (bytes, etag) = file;
      res.headers.set(HttpHeaders.etagHeader, etag);
      if (request.headers.value(HttpHeaders.ifNoneMatchHeader) == etag) {
        res.statusCode = HttpStatus.notModified;
        return;
      }
      res.contentLength = bytes.length;
      if (request.method == 'GET') res.add(bytes);
    } catch (_) {
      // The display went away mid-request; nothing to do.
    } finally {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> _serveState(HttpRequest request) async {
    final q = request.uri.queryParameters;
    final client = q['c'];
    final viewer = client != null && client.length <= 40
        ? client
        : request.connectionInfo!.remoteAddress.address;
    _seen[viewer] = DateTime.now().millisecondsSinceEpoch;
    _countViewers();
    if (q['rev'] == '${feed.revision}' && _enabled) {
      await _changed.future.timeout(holdFor, onTimeout: () {});
    }
    final body = utf8.encode(
      _enabled
          ? '{"rev":${feed.revision},"state":${feed.state}}'
          : '{"rev":-1,"ended":true}',
    );
    request.response.headers
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..contentType = ContentType.json;
    request.response.contentLength = body.length;
    request.response.add(body);
  }

  Future<(Uint8List, String)?> _load(String asset) {
    final hit = _assets[asset];
    if (hit != null) return Future.value(hit);
    return _pendingAssets[asset] ??= () async {
      try {
        final data = await _bundle.load(asset);
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        final etag = _etags[asset] ??= '"${_fnv(bytes).toRadixString(16)}"';
        final entry = (bytes, etag);
        // Map art is large: keep only the page's own small files in memory.
        if (bytes.length < 64 * 1024) _assets[asset] = entry;
        return entry;
      } catch (_) {
        return null;
      } finally {
        unawaited(Future(() => _pendingAssets.remove(asset)));
      }
    }();
  }

  static int _fnv(Uint8List bytes) {
    var h = 0x811C9DC5;
    for (final b in bytes) {
      h ^= b;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h ^ bytes.length;
  }

  static ContentType _type(String path) {
    if (path.endsWith('.html')) return ContentType.html;
    if (path.endsWith('.js')) {
      return ContentType('application', 'javascript', charset: 'utf-8');
    }
    if (path.endsWith('.css'))
      return ContentType('text', 'css', charset: 'utf-8');
    if (path.endsWith('.json')) return ContentType.json;
    if (path.endsWith('.webp')) return ContentType('image', 'webp');
    if (path.endsWith('.ttf')) return ContentType('font', 'ttf');
    return ContentType.binary;
  }
}
