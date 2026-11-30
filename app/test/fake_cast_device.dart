import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:game_night/services/cast/cast.dart';
import 'package:game_night/services/cast/cast_channel.dart';

/// A Cast device on loopback that speaks the real Cast v2 framing (without
/// TLS) and simulates the receiver platform: CONNECT, heartbeat, GET_STATUS,
/// LAUNCH, STOP and one custom namespace. Tests drive failures with
/// [dropConnections], [silent], [stopApp] and [switchToOtherApp].
/// With a DashCast app ID and namespace it plays DashCast; see [navigate].
class FakeCastDevice {
  FakeCastDevice._(this._server, this.appId, this.namespace) {
    _server.listen(_accept);
  }

  static Future<FakeCastDevice> start({
    String appId = 'APP1',
    String namespace = questCastNamespace,
    int port = 0,
  }) async => FakeCastDevice._(
    await ServerSocket.bind(InternetAddress.loopbackIPv4, port),
    appId,
    namespace,
  );

  final ServerSocket _server;
  final String appId;

  /// The receiver's custom namespace.
  final String namespace;
  final _connections = <_Conn>[];
  var _sessions = 0;

  int get port => _server.port;
  CastDevice get device => CastDevice(
    id: 'tv-1',
    name: 'Living Room TV',
    model: 'Chromecast',
    host: '127.0.0.1',
    port: port,
  );

  /// Running applications, as reported in RECEIVER_STATUS.
  final apps = <Map<String, Object?>>[];

  /// Messages the phone sent on [namespace], decoded.
  final received = <Map<String, dynamic>>[];
  final _receivedController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Receiver-namespace requests, in order (GET_STATUS, LAUNCH, STOP, ...).
  final requests = <String>[];

  int get launches => requests.where((r) => r == 'LAUNCH').length;
  int get connectionCount => _connections.length;
  int accepted = 0;

  /// When set, LAUNCH answers LAUNCH_ERROR with this reason.
  String? launchError;

  /// How long a launched receiver page takes to register its namespace.
  Duration readyAfter = Duration.zero;

  /// Stop answering anything (half-open link). Data is still read.
  bool silent = false;

  /// Starts our receiver as if another phone or an earlier run launched it.
  Map<String, Object?> runReceiver({bool ready = true}) {
    _sessions++;
    final app = <String, Object?>{
      'appId': appId,
      'displayName': 'Game Night',
      'sessionId': 'session-$_sessions',
      'transportId': 'transport-$_sessions',
      'isIdleScreen': false,
      'namespaces': [
        {'name': nsConnection},
        if (ready) {'name': namespace},
      ],
    };
    apps
      ..clear()
      ..add(app);
    return app;
  }

  /// The receiver page asks the phone to resend its state.
  void requestSync() {
    final app = _ourApp;
    if (app == null) return;
    for (final c in _connections) {
      c.send(
        app['transportId'] as String,
        c.sender ?? '*',
        questCastNamespace,
        {'type': 'sync'},
      );
    }
  }

  /// DashCast's top-level navigation to the page: the receiver SDK unloads,
  /// so its namespace disappears and senders' virtual connections close.
  /// The app session itself keeps running.
  void navigate() {
    final app = _ourApp;
    if (app == null) return;
    (app['namespaces'] as List).removeWhere(
      (n) => (n as Map)['name'] == namespace,
    );
    for (final c in _connections) {
      c.send(app['transportId'] as String, c.sender ?? '*', nsConnection, {
        'type': 'CLOSE',
      });
    }
  }

  /// Someone pressed "stop" on the TV: the app closes, every sender is told.
  void stopApp({bool backToIdle = true}) {
    apps.clear();
    if (backToIdle) apps.add(_backdrop);
    _broadcastStatus();
  }

  /// Someone opened another app on the TV.
  void switchToOtherApp() {
    apps
      ..clear()
      ..add({
        'appId': 'OTHER',
        'displayName': 'Video',
        'sessionId': 'other',
        'transportId': 'other-transport',
        'isIdleScreen': false,
        'namespaces': <Object?>[],
      });
    _broadcastStatus();
  }

  /// Network blip: every socket dies; the device itself keeps running.
  void dropConnections() {
    for (final c in [..._connections]) {
      c.socket.destroy();
    }
    _connections.clear();
  }

  Future<void> close() async {
    dropConnections();
    await _server.close();
  }

  /// The next state message the phone sends.
  Future<Map<String, dynamic>> nextState({
    bool Function(Map<String, dynamic> state)? where,
    Duration timeout = const Duration(seconds: 3),
  }) => _receivedController.stream
      .where((m) => m['type'] == 'state')
      .map((m) => m['state'] as Map<String, dynamic>)
      .firstWhere(where ?? (_) => true)
      .timeout(timeout);

  Map<String, dynamic>? get lastState {
    for (final m in received.reversed) {
      if (m['type'] == 'state') return m['state'] as Map<String, dynamic>;
    }
    return null;
  }

  Map<String, Object?>? get _ourApp {
    for (final a in apps) {
      if (a['appId'] == appId) return a;
    }
    return null;
  }

  static const _backdrop = {
    'appId': 'E8C28D3C',
    'displayName': 'Backdrop',
    'sessionId': 'backdrop',
    'transportId': 'backdrop-transport',
    'isIdleScreen': true,
    'namespaces': <Object?>[],
  };

  Map<String, Object?> _status(int requestId) => {
    'type': 'RECEIVER_STATUS',
    'requestId': requestId,
    'status': {
      'applications': [...apps],
      'volume': {'level': 1.0, 'muted': false},
    },
  };

  /// Like a real device, tells every other connected sender about changes.
  void _broadcastStatus({_Conn? except}) {
    for (final c in _connections) {
      if (c == except) continue;
      c.send(platformReceiverId, '*', nsReceiver, _status(0));
    }
  }

  void _accept(Socket socket) {
    accepted++;
    final conn = _Conn(socket);
    _connections.add(conn);
    final decoder = CastFrameDecoder();
    socket.listen(
      (chunk) {
        for (final m in decoder.add(chunk)) {
          _handle(conn, m);
        }
      },
      onError: (_) => _connections.remove(conn),
      onDone: () => _connections.remove(conn),
    );
  }

  void _handle(_Conn conn, CastMessage m) {
    conn.sender = m.source;
    if (silent) return;
    final json = m.json ?? const {};
    switch (m.namespace) {
      case nsHeartbeat:
        if (json['type'] == 'PING') {
          conn.send(m.destination, m.source, nsHeartbeat, {'type': 'PONG'});
        }
      case nsReceiver:
        final id = json['requestId'] as int? ?? 0;
        final type = json['type'] as String;
        requests.add(type);
        switch (type) {
          case 'GET_STATUS':
            conn.send(platformReceiverId, m.source, nsReceiver, _status(id));
          case 'LAUNCH':
            if (launchError != null) {
              conn.send(platformReceiverId, m.source, nsReceiver, {
                'type': 'LAUNCH_ERROR',
                'reason': launchError,
                'requestId': id,
              });
              return;
            }
            final ready = readyAfter == Duration.zero;
            final app = runReceiver(ready: ready);
            if (!ready) {
              Timer(readyAfter, () {
                if (apps.contains(app)) {
                  (app['namespaces'] as List).add({'name': namespace});
                }
              });
            }
            conn.send(platformReceiverId, m.source, nsReceiver, _status(id));
            _broadcastStatus(except: conn);
          case 'STOP':
            apps
              ..clear()
              ..add(_backdrop);
            conn.send(platformReceiverId, m.source, nsReceiver, _status(id));
            _broadcastStatus(except: conn);
        }
      case _ when m.namespace == namespace:
        if (m.destination == _ourApp?['transportId']) {
          final msg = json;
          received.add(msg);
          _receivedController.add(msg);
        }
    }
  }
}

class _Conn {
  _Conn(this.socket);
  final Socket socket;
  String? sender;

  void send(
    String source,
    String destination,
    String namespace,
    Map<String, Object?> json,
  ) {
    try {
      socket.add(
        CastMessage(
          source: source,
          destination: destination,
          namespace: namespace,
          payload: jsonEncode(json),
        ).frame(),
      );
    } catch (_) {}
  }
}
