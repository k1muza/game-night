// Local-network helpers shared by the embedded servers (local referee and
// quest display). dart:io only.
import 'dart:io';

/// True for RFC 1918 private IPv4 addresses (10/8, 172.16/12, 192.168/16).
bool isPrivateIPv4(String address) {
  final parsed = InternetAddress.tryParse(address);
  if (parsed == null || parsed.type != InternetAddressType.IPv4) return false;
  final bytes = parsed.rawAddress;
  return bytes[0] == 10 ||
      (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
      (bytes[0] == 192 && bytes[1] == 168);
}

/// The private IPv4 address other devices on the same Wi-Fi or hotspot can
/// reach this device on. Prefers hotspot and Wi-Fi interfaces; ignores VPN
/// and cellular interfaces.
Future<String> localNetworkAddress() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLoopback: false,
    includeLinkLocal: false,
  );
  final candidates = <(String, String)>[
    for (final interface in interfaces)
      if (!_isVpnInterface(interface.name) &&
          !_isCellularInterface(interface.name))
        for (final address in interface.addresses)
          if (address.type == InternetAddressType.IPv4 &&
              isPrivateIPv4(address.address))
            (interface.name, address.address),
  ];
  if (candidates.isEmpty) {
    throw const SocketException(
      'Could not identify a private local-network address. Connect to Wi-Fi or a hotspot and disable any VPN.',
    );
  }
  if (candidates.length == 1) return candidates.single.$2;
  for (final candidate in candidates) {
    final address = candidate.$2;
    if (address.startsWith('172.20.10.') ||
        address.startsWith('192.168.43.') ||
        address.startsWith('192.168.49.') ||
        address.startsWith('192.168.137.')) {
      return address;
    }
  }
  final wifi = candidates.where(
    (candidate) =>
        _isWifiInterface(candidate.$1) && !_isVpnInterface(candidate.$1),
  );
  if (wifi.length == 1) return wifi.single.$2;
  return candidates.first.$2;
}

bool _isWifiInterface(String name) => RegExp(
  r'(wlan|wifi|swlan|en\d*|ap\d*|eth\d*|ethernet)',
  caseSensitive: false,
).hasMatch(name);

bool _isVpnInterface(String name) => RegExp(
  r'(vpn|tun|tap|utun|ppp|ipsec|wireguard|zt|tailscale|llw\d*|p2p)',
  caseSensitive: false,
).hasMatch(name);

bool _isCellularInterface(String name) => RegExp(
  r'(rmnet|r_mnet|ccmni|pdp_ip|clat|wwan|cell|mobile|radio)',
  caseSensitive: false,
).hasMatch(name);
