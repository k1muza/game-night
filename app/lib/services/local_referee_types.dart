import 'package:flutter/foundation.dart';

import '../session/session_controller.dart';

enum RefereeConnectionStatus {
  /// Not hosting.
  idle,

  /// Hosting; no referee page is connected yet.
  waiting,

  /// A referee page is connected and has the current game state.
  connected,

  /// The referee page went away (closed, locked phone, Wi-Fi). It reconnects
  /// by itself while the host keeps serving.
  disconnected,

  /// This platform cannot host (web builds).
  unsupported,
}

/// Hosts the browser referee: a small local web server that serves the
/// referee page and its live connection. The referee phone only needs a
/// browser on the same Wi-Fi or hotspot; the host stays authoritative.
abstract class LocalRefereeService extends ChangeNotifier {
  LocalRefereeService(this.controller);

  final SessionController controller;

  bool get supported;

  /// The server is running for the current session.
  bool get hosting;

  /// A referee page is connected and ready.
  bool get isHostConnected;
  bool get correctionRequested;
  RefereeConnectionStatus get status;

  /// The address the referee opens, e.g. `http://192.168.1.20:8095/`.
  String? get url;
  String? get connectionError;

  /// Starts serving the referee page for the current Sprint or Tabuu
  /// referee session. Does nothing if already hosting this session.
  Future<void> startHost();
  Future<void> stop();

  /// Ends refereeing and continues the game on this phone alone.
  Future<void> takeOverClassic();
  void acknowledgeCorrection();
  void pauseForBackground();
  Future<void> resumeFromBackground();
}
