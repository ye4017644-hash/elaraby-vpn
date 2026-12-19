enum VpnProtocol {
  vless('vless'),
  vmess('vmess'),
  trojan('trojan'),
  shadowsocks('shadowsocks'),
  hysteria2('hysteria2');

  const VpnProtocol(this.wireName);

  final String wireName;

  static VpnProtocol? tryParse(String? value) {
    if (value == null) return null;
    final normalized = value.trim().toLowerCase();
    for (final protocol in VpnProtocol.values) {
      if (protocol.wireName == normalized) return protocol;
    }
    if (normalized == 'ss') return VpnProtocol.shadowsocks;
    if (normalized == 'hy2') return VpnProtocol.hysteria2;
    return null;
  }
}

enum TransportType {
  tcp('tcp'),
  ws('ws'),
  grpc('grpc'),
  http('http');

  const TransportType(this.wireName);

  final String wireName;

  static TransportType? tryParse(String? value) {
    if (value == null) return null;
    final normalized = value.trim().toLowerCase();
    for (final transport in TransportType.values) {
      if (transport.wireName == normalized) return transport;
    }
    if (normalized == 'h2') return TransportType.http;
    return null;
  }
}

enum SecurityType {
  none('none'),
  tls('tls'),
  reality('reality');

  const SecurityType(this.wireName);

  final String wireName;

  static SecurityType? tryParse(String? value) {
    if (value == null) return null;
    final normalized = value.trim().toLowerCase();
    for (final security in SecurityType.values) {
      if (security.wireName == normalized) return security;
    }
    return null;
  }
}

enum ProfileSource {
  uri('uri'),
  qr('qr'),
  manual('manual'),
  subscription('subscription');

  const ProfileSource(this.wireName);

  final String wireName;

  static ProfileSource? tryParse(String? value) {
    if (value == null) return null;
    final normalized = value.trim().toLowerCase();
    for (final source in ProfileSource.values) {
      if (source.wireName == normalized) return source;
    }
    return null;
  }
}
