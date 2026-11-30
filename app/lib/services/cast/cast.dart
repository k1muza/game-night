// Google Cast for the quest map: shared types and the interface the UI uses.
// The implementation (cast_session_io.dart) speaks the Cast v2 protocol from
// Dart; devices are found by the small native discovery channels in
// MainActivity.kt and AppDelegate.swift. See docs/cast-to-tv.md.
import 'package:flutter/foundation.dart';

/// The Custom Web Receiver's application ID from the Cast SDK Developer
/// Console. Set with --dart-define=CAST_APP_ID=XXXXXXXX. Builds without one
/// cast through DashCast instead (see [useDashCast]).
const castAppId = String.fromEnvironment('CAST_APP_ID');

/// Custom message namespace shared with cast_receiver/receiver.js.
const questCastNamespace = 'urn:x-cast:com.gamenight.quest';

/// Builds without [castAppId] cast through DashCast, a free, already
/// registered generic receiver that opens a web page on the TV: here, this
/// phone's browser display. No Cast console registration is needed. Turn it
/// off with --dart-define=CAST_DASHCAST=false.
const useDashCast = bool.fromEnvironment('CAST_DASHCAST', defaultValue: true);

/// DashCast's app ID and namespace (the pair Home Assistant/pychromecast
/// use). Overridable in case it moves, e.g. to the original stestagg
/// receiver: 5C3F0A3C / urn:x-cast:es.offd.dashcast.
const dashCastAppId = String.fromEnvironment(
  'CAST_DASHCAST_APP_ID',
  defaultValue: '84912283',
);
const dashCastNamespace = String.fromEnvironment(
  'CAST_DASHCAST_NAMESPACE',
  defaultValue: 'urn:x-cast:com.madmod.dashcast',
);

/// A page this phone serves that a generic receiver (DashCast) opens on the
/// TV. Notifies when its address may have changed.
abstract class CastPage implements Listenable {
  /// Starts serving the page if needed and returns its URL. Throws with a
  /// user-facing message if it can't.
  Future<String> open();

  /// The page's URL, or null while it is not served.
  String? get url;

  /// Stops serving the page if [open] started it.
  Future<void> release();
}

/// A Cast receiver found on the local network.
@immutable
class CastDevice {
  const CastDevice({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    this.model = '',
    this.video = true,
  });

  /// Stable device ID (the mDNS `id` TXT record), kept across IP changes.
  final String id;
  final String name;
  final String model;
  final String host;
  final int port;

  /// False for audio-only devices such as speakers.
  final bool video;

  factory CastDevice.fromJson(Map<String, Object?> j) => CastDevice(
    id: j['id'] as String,
    name: j['name'] as String? ?? 'TV',
    model: j['model'] as String? ?? '',
    host: j['host'] as String,
    port: (j['port'] as num?)?.toInt() ?? 8009,
    video: j['video'] as bool? ?? true,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'model': model,
    'host': host,
    'port': port,
    'video': video,
  };

  CastDevice withAddress(String host, int port) => CastDevice(
    id: id,
    name: name,
    model: model,
    host: host,
    port: port,
    video: video,
  );

  @override
  bool operator ==(Object other) =>
      other is CastDevice &&
      other.id == id &&
      other.name == name &&
      other.model == model &&
      other.host == host &&
      other.port == port &&
      other.video == video;

  @override
  int get hashCode => Object.hash(id, name, model, host, port, video);

  @override
  String toString() => 'CastDevice($name, $host:$port)';
}

enum CastStatus {
  /// Not casting.
  idle,

  /// Opening the receiver on the TV.
  connecting,

  /// The TV shows the quest map and follows the game.
  connected,

  /// The connection dropped; retrying in the background. The TV keeps the
  /// last map on screen with a "reconnecting" note.
  reconnecting,
}

/// Google Cast state for the "Cast to TV" sheet.
abstract class CastController extends ChangeNotifier {
  /// Cast receivers that can show video, sorted by name.
  List<CastDevice> get devices;

  /// True while the sheet (or a reconnect) is looking for devices.
  bool get scanning;

  /// The device being cast to, if any.
  CastDevice? get device;
  CastStatus get status;

  /// Why the last attempt failed or casting ended, for the user.
  String? get error;

  /// A line about how casting works in this build, shown in the sheet.
  String? get note => null;

  /// Device discovery runs while at least one caller holds a scan.
  void startScan();
  void stopScan();

  /// Opens the quest map on [device], joining it if already running there.
  Future<void> connect(CastDevice device);

  /// Stops the receiver on the TV and ends casting.
  Future<void> disconnect();

  /// Re-checks the connection after the OS suspended the app.
  Future<void> resumeFromBackground();

  /// Rejoins the TV this phone was casting to before the app restarted, if
  /// the quest map is still open there. Never launches anything new.
  Future<void> recoverLastSession();
}
