import 'package:elaraby_engine/models/models.dart';
import 'package:material_ui/material_ui.dart';

import 'ltr_text.dart';

/// Returns the display label for a [VpnProtocol].
String formatProtocolName(VpnProtocol protocol) {
  switch (protocol) {
    case VpnProtocol.vless:
      return 'VLESS';
    case VpnProtocol.vmess:
      return 'VMESS';
    case VpnProtocol.trojan:
      return 'TROJAN';
    case VpnProtocol.shadowsocks:
      return 'SHADOWSOCKS';
    case VpnProtocol.hysteria2:
      return 'HYSTERIA2';
  }
}

/// Returns the actual transport display label for a [Profile].
///
/// Hysteria2 always runs over QUIC/UDP regardless of the default `tcp` field.
String formatTransportName(Profile profile) {
  if (profile.protocol == VpnProtocol.hysteria2) {
    return 'QUIC';
  }
  switch (profile.transport) {
    case TransportType.tcp:
      return 'TCP';
    case TransportType.ws:
      return 'WS';
    case TransportType.grpc:
      return 'GRPC';
    case TransportType.http:
      return 'HTTP';
  }
}

/// Returns the security layer display label, or `null` when security is `none`.
String? formatSecurityName(SecurityType security) {
  switch (security) {
    case SecurityType.none:
      return null;
    case SecurityType.tls:
      return 'TLS';
    case SecurityType.reality:
      return 'REALITY';
  }
}

/// Formats real protocol details in a compact, strictly technical summary:
/// e.g. `VLESS · TCP · REALITY`, `VLESS · WS · TLS`, `HYSTERIA2 · QUIC · TLS`,
/// or `SHADOWSOCKS · TCP`.
String formatProtocolSummary(Profile profile) {
  final parts = <String>[
    formatProtocolName(profile.protocol),
    formatTransportName(profile),
  ];
  final securityLabel = formatSecurityName(profile.security);
  if (securityLabel != null) {
    parts.add(securityLabel);
  }
  return parts.join(' \u00B7 ');
}

/// Compact pill displaying [formatProtocolSummary] strictly LTR.
class ProtocolSummaryBadge extends StatelessWidget {
  const ProtocolSummaryBadge({
    super.key,
    required this.profile,
    this.compact = false,
    this.accentColor,
  });

  final Profile profile;
  final bool compact;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tint = accentColor ?? colorScheme.primary;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: tint.withAlpha(28),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tint.withAlpha(90), width: 1),
      ),
      child: LtrText(
        formatProtocolSummary(profile),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style:
            (compact ? theme.textTheme.labelSmall : theme.textTheme.labelMedium)
                ?.copyWith(
                  color: tint,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
      ),
    );
  }
}
