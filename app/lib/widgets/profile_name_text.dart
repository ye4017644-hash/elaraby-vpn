import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Renders a profile/server title cleanly on every platform.
///
/// On Windows, `Segoe UI Emoji` renders country flag emoji pairs (Regional
/// Indicator Symbols, e.g. `🇳🇱`, `🇪🇺`) as plain small letters (`NL`, `EU`).
/// This widget detects those flag pairs on Windows and replaces them inline
/// with crisp, offline-rendered miniature flags (or a styled country-code
/// pill for uncommon codes), while preserving native emoji on Android.
class ProfileNameText extends StatelessWidget {
  const ProfileNameText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.renderFlagsOverride,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  /// Optional test hook to force custom flag rendering regardless of host OS.
  final bool? renderFlagsOverride;

  static const int _regionalIndicatorStart = 0x1F1E6;
  static const int _regionalIndicatorEnd = 0x1F1FF;

  static bool _isRegionalIndicator(int codePoint) {
    return codePoint >= _regionalIndicatorStart &&
        codePoint <= _regionalIndicatorEnd;
  }

  /// Splits [input] into plain text and 2-letter ISO country codes extracted
  /// from Regional Indicator flag emoji pairs.
  static List<_NameSegment> parseSegments(String input) {
    final runes = input.runes.toList(growable: false);
    final segments = <_NameSegment>[];
    final buffer = StringBuffer();

    var i = 0;
    while (i < runes.length) {
      if (i + 1 < runes.length &&
          _isRegionalIndicator(runes[i]) &&
          _isRegionalIndicator(runes[i + 1])) {
        if (buffer.isNotEmpty) {
          segments.add(_NameSegment.text(buffer.toString()));
          buffer.clear();
        }
        final first = String.fromCharCode(
          'A'.codeUnitAt(0) + (runes[i] - _regionalIndicatorStart),
        );
        final second = String.fromCharCode(
          'A'.codeUnitAt(0) + (runes[i + 1] - _regionalIndicatorStart),
        );
        segments.add(_NameSegment.flag('$first$second'));
        i += 2;
      } else {
        buffer.writeCharCode(runes[i]);
        i++;
      }
    }

    if (buffer.isNotEmpty) {
      segments.add(_NameSegment.text(buffer.toString()));
    }
    return segments;
  }

  @override
  Widget build(BuildContext context) {
    final shouldRenderFlags = renderFlagsOverride ?? Platform.isWindows;
    if (!shouldRenderFlags) {
      return Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
      );
    }

    final segments = parseSegments(text);
    final hasFlags = segments.any((_NameSegment s) => s.countryCode != null);
    if (!hasFlags) {
      return Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
      );
    }

    final effectiveStyle = style ?? DefaultTextStyle.of(context).style;
    final fontSize = effectiveStyle.fontSize ?? 15.0;
    final flagHeight = (fontSize * 0.92).clamp(13.0, 18.0);
    final flagWidth = flagHeight * 1.42;

    return Text.rich(
      TextSpan(
        style: effectiveStyle,
        children: segments.map<InlineSpan>((_NameSegment segment) {
          final code = segment.countryCode;
          if (code == null) {
            return TextSpan(text: segment.plainText);
          }
          return WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 2),
              child: _MiniCountryFlag(
                countryCode: code,
                width: flagWidth,
                height: flagHeight,
              ),
            ),
          );
        }).toList(growable: false),
      ),
      maxLines: maxLines,
      overflow: overflow ?? TextOverflow.clip,
    );
  }
}

class _NameSegment {
  const _NameSegment.text(this.plainText) : countryCode = null;
  const _NameSegment.flag(this.countryCode) : plainText = null;

  final String? plainText;
  final String? countryCode;
}

class _MiniCountryFlag extends StatelessWidget {
  const _MiniCountryFlag({
    required this.countryCode,
    required this.width,
    required this.height,
  });

  final String countryCode;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasCustomPainter = _FlagPainter.isSupported(countryCode);

    if (!hasCustomPainter) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer.withAlpha(180),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: colorScheme.primary.withAlpha(90),
            width: 0.8,
          ),
        ),
        child: Text(
          countryCode,
          style: TextStyle(
            fontSize: (height * 0.68).clamp(9.0, 12.0),
            fontWeight: FontWeight.w700,
            color: colorScheme.onPrimaryContainer,
            height: 1.1,
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          border: Border.all(
            color: Colors.white.withAlpha(45),
            width: 0.5,
          ),
        ),
        child: CustomPaint(
          size: Size(width, height),
          painter: _FlagPainter(countryCode),
        ),
      ),
    );
  }
}

class _FlagPainter extends CustomPainter {
  const _FlagPainter(this.code);

  final String code;

  static const Map<String, List<Color>> _horizontalStripes =
      <String, List<Color>>{
        'NL': <Color>[Color(0xFFAE1C28), Color(0xFFFFFFFF), Color(0xFF21468B)],
        'DE': <Color>[Color(0xFF111111), Color(0xFFDD0000), Color(0xFFFFCE00)],
        'LT': <Color>[Color(0xFFFDB913), Color(0xFF006A44), Color(0xFFC1272D)],
        'RU': <Color>[Color(0xFFFFFFFF), Color(0xFF0039A6), Color(0xFFD52B1E)],
        'UA': <Color>[Color(0xFF005BBB), Color(0xFFFFD500)],
        'PL': <Color>[Color(0xFFFFFFFF), Color(0xFFDC143C)],
        'AT': <Color>[Color(0xFFED2939), Color(0xFFFFFFFF), Color(0xFFED2939)],
        'EE': <Color>[Color(0xFF0072CE), Color(0xFF111111), Color(0xFFFFFFFF)],
        'LV': <Color>[Color(0xFF9E3039), Color(0xFFFFFFFF), Color(0xFF9E3039)],
        'HU': <Color>[Color(0xFFCD2A3E), Color(0xFFFFFFFF), Color(0xFF436F4D)],
        'BG': <Color>[Color(0xFFFFFFFF), Color(0xFF00966E), Color(0xFFD62612)],
        'LU': <Color>[Color(0xFFEF3340), Color(0xFFFFFFFF), Color(0xFF00A3E0)],
        'AM': <Color>[Color(0xFFD90012), Color(0xFF0033A0), Color(0xFFF2A800)],
        'ES': <Color>[Color(0xFFAA151B), Color(0xFFF1BF00), Color(0xFFAA151B)],
        'EG': <Color>[Color(0xFFCE1126), Color(0xFFFFFFFF), Color(0xFF111111)],
        'IN': <Color>[Color(0xFFFF9933), Color(0xFFFFFFFF), Color(0xFF138808)],
        'ID': <Color>[Color(0xFFFF0000), Color(0xFFFFFFFF)],
        'SG': <Color>[Color(0xFFEF3340), Color(0xFFFFFFFF)],
        'TH': <Color>[
          Color(0xFFA51931),
          Color(0xFFF4F5F8),
          Color(0xFF2D2A4A),
          Color(0xFF2D2A4A),
          Color(0xFFF4F5F8),
          Color(0xFFA51931),
        ],
        'RS': <Color>[Color(0xFFC6363C), Color(0xFF0C4076), Color(0xFFFFFFFF)],
        'HR': <Color>[Color(0xFFFF0000), Color(0xFFFFFFFF), Color(0xFF171796)],
        'SK': <Color>[Color(0xFFFFFFFF), Color(0xFF0B4EA2), Color(0xFFEE1C25)],
        'SI': <Color>[Color(0xFFFFFFFF), Color(0xFF005DA4), Color(0xFFED1C24)],
        'AZ': <Color>[Color(0xFF00B5E2), Color(0xFFEF3340), Color(0xFF509E2F)],
        'UZ': <Color>[Color(0xFF0099B5), Color(0xFFFFFFFF), Color(0xFF1EB53A)],
        'AR': <Color>[Color(0xFF74ACDF), Color(0xFFFFFFFF), Color(0xFF74ACDF)],
        'CO': <Color>[
          Color(0xFFFCD116),
          Color(0xFFFCD116),
          Color(0xFF003893),
          Color(0xFFCE1126),
        ],
        'IR': <Color>[Color(0xFF239F40), Color(0xFFFFFFFF), Color(0xFFDA0000)],
        'IQ': <Color>[Color(0xFFCE1126), Color(0xFFFFFFFF), Color(0xFF111111)],
        'TJ': <Color>[Color(0xFFCC0000), Color(0xFFFFFFFF), Color(0xFF006600)],
        'IL': <Color>[
          Color(0xFFFFFFFF),
          Color(0xFF0038B8),
          Color(0xFFFFFFFF),
          Color(0xFFFFFFFF),
          Color(0xFF0038B8),
          Color(0xFFFFFFFF),
        ],
      };

  static const Map<String, List<Color>> _verticalStripes =
      <String, List<Color>>{
        'FR': <Color>[Color(0xFF0055A4), Color(0xFFFFFFFF), Color(0xFFEF4135)],
        'IT': <Color>[Color(0xFF009246), Color(0xFFFFFFFF), Color(0xFFCE2B37)],
        'BE': <Color>[Color(0xFF111111), Color(0xFFFDDA24), Color(0xFFEF3340)],
        'IE': <Color>[Color(0xFF169B62), Color(0xFFFFFFFF), Color(0xFFFF883E)],
        'RO': <Color>[Color(0xFF002B7F), Color(0xFFFCD116), Color(0xFFCE1126)],
        'MD': <Color>[Color(0xFF0046AE), Color(0xFFFFD200), Color(0xFFCC092F)],
        'CA': <Color>[Color(0xFFD80621), Color(0xFFFFFFFF), Color(0xFFD80621)],
        'MX': <Color>[Color(0xFF006847), Color(0xFFFFFFFF), Color(0xFFCE1126)],
        'NG': <Color>[Color(0xFF008751), Color(0xFFFFFFFF), Color(0xFF008751)],
        'PE': <Color>[Color(0xFFD91023), Color(0xFFFFFFFF), Color(0xFFD91023)],
        'MT': <Color>[Color(0xFFFFFFFF), Color(0xFFCF142B)],
        'DZ': <Color>[Color(0xFF006233), Color(0xFFFFFFFF)],
        'PK': <Color>[
          Color(0xFFFFFFFF),
          Color(0xFF01411C),
          Color(0xFF01411C),
          Color(0xFF01411C),
        ],
      };

  static const Set<String> _specialCodes = <String>{
    'EU',
    'AL',
    'FI',
    'SE',
    'NO',
    'DK',
    'IS',
    'CH',
    'GB',
    'UK',
    'US',
    'JP',
    'KR',
    'TR',
    'AE',
    'SA',
    'QA',
    'KW',
    'CZ',
    'KZ',
    'BR',
    'VN',
    'HK',
    'TW',
    'AU',
    'NZ',
    'GR',
    'PT',
    'CY',
    'GE',
    'BY',
    'MY',
    'PH',
    'CL',
    'ZA',
    'BD',
    'MA',
    'TN',
    'CN',
  };

  static bool isSupported(String code) {
    return _horizontalStripes.containsKey(code) ||
        _verticalStripes.containsKey(code) ||
        _specialCodes.contains(code);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final hColors = _horizontalStripes[code];
    if (hColors != null) {
      final bandH = h / hColors.length;
      for (var i = 0; i < hColors.length; i++) {
        canvas.drawRect(
          Rect.fromLTWH(0, i * bandH, w, bandH + 0.5),
          Paint()..color = hColors[i],
        );
      }
      return;
    }

    final vColors = _verticalStripes[code];
    if (vColors != null) {
      final bandW = w / vColors.length;
      for (var i = 0; i < vColors.length; i++) {
        canvas.drawRect(
          Rect.fromLTWH(i * bandW, 0, bandW + 0.5, h),
          Paint()..color = vColors[i],
        );
      }
      return;
    }

    switch (code) {
      case 'EU':
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = const Color(0xFF003399),
        );
        final starPaint = Paint()..color = const Color(0xFFFFCC00);
        final cx = w / 2;
        final cy = h / 2;
        final r = h * 0.30;
        for (var i = 0; i < 12; i++) {
          final a = (i * 2.0 * math.pi) / 12.0;
          canvas.drawCircle(
            Offset(cx + math.cos(a) * r, cy + math.sin(a) * r),
            h * 0.055,
            starPaint,
          );
        }
        return;

      case 'FI':
        _paintNordicCross(
          canvas,
          size,
          bg: const Color(0xFFFFFFFF),
          cross: const Color(0xFF003580),
        );
        return;

      case 'SE':
        _paintNordicCross(
          canvas,
          size,
          bg: const Color(0xFF006AA7),
          cross: const Color(0xFFFECC02),
        );
        return;

      case 'DK':
        _paintNordicCross(
          canvas,
          size,
          bg: const Color(0xFFC8102E),
          cross: const Color(0xFFFFFFFF),
        );
        return;

      case 'NO':
        _paintNordicCross(
          canvas,
          size,
          bg: const Color(0xFFBA0C2F),
          cross: const Color(0xFFFFFFFF),
          innerCross: const Color(0xFF00205B),
        );
        return;

      case 'CH':
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = const Color(0xFFFF0000),
        );
        final white = Paint()..color = const Color(0xFFFFFFFF);
        canvas.drawRect(
          Rect.fromCenter(center: Offset(w / 2, h / 2), width: w * 0.44, height: h * 0.22),
          white,
        );
        canvas.drawRect(
          Rect.fromCenter(center: Offset(w / 2, h / 2), width: h * 0.22, height: h * 0.64),
          white,
        );
        return;

      case 'GB':
      case 'UK':
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = const Color(0xFF012169),
        );
        final diagWhite = Paint()
          ..color = const Color(0xFFFFFFFF)
          ..strokeWidth = h * 0.22;
        canvas.drawLine(Offset.zero, Offset(w, h), diagWhite);
        canvas.drawLine(Offset(w, 0), Offset(0, h), diagWhite);
        final diagRed = Paint()
          ..color = const Color(0xFFC8102E)
          ..strokeWidth = h * 0.10;
        canvas.drawLine(Offset.zero, Offset(w, h), diagRed);
        canvas.drawLine(Offset(w, 0), Offset(0, h), diagRed);
        final crossWhite = Paint()..color = const Color(0xFFFFFFFF);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.35, w, h * 0.30), crossWhite);
        canvas.drawRect(Rect.fromLTWH(w * 0.39, 0, w * 0.22, h), crossWhite);
        final crossRed = Paint()..color = const Color(0xFFC8102E);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.41, w, h * 0.18), crossRed);
        canvas.drawRect(Rect.fromLTWH(w * 0.43, 0, w * 0.14, h), crossRed);
        return;

      case 'US':
        final stripeH = h / 7.0;
        for (var i = 0; i < 7; i++) {
          canvas.drawRect(
            Rect.fromLTWH(0, i * stripeH, w, stripeH + 0.5),
            Paint()
              ..color = i.isEven
                  ? const Color(0xFFB22234)
                  : const Color(0xFFFFFFFF),
          );
        }
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w * 0.44, h * 0.54),
          Paint()..color = const Color(0xFF3C3B6E),
        );
        return;

      case 'JP':
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = const Color(0xFFFFFFFF),
        );
        canvas.drawCircle(
          Offset(w / 2, h / 2),
          h * 0.28,
          Paint()..color = const Color(0xFFBC002D),
        );
        return;

      case 'TR':
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = const Color(0xFFE30A17),
        );
        canvas.drawCircle(
          Offset(w * 0.42, h / 2),
          h * 0.26,
          Paint()..color = const Color(0xFFFFFFFF),
        );
        canvas.drawCircle(
          Offset(w * 0.47, h / 2),
          h * 0.21,
          Paint()..color = const Color(0xFFE30A17),
        );
        canvas.drawCircle(
          Offset(w * 0.63, h / 2),
          h * 0.08,
          Paint()..color = const Color(0xFFFFFFFF),
        );
        return;

      case 'AE':
        final bandH = h / 3.0;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, bandH + 0.5), Paint()..color = const Color(0xFF00732F));
        canvas.drawRect(Rect.fromLTWH(0, bandH, w, bandH + 0.5), Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawRect(Rect.fromLTWH(0, bandH * 2, w, bandH + 0.5), Paint()..color = const Color(0xFF111111));
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.26, h), Paint()..color = const Color(0xFFFF0000));
        return;

      case 'CZ':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h / 2), Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawRect(Rect.fromLTWH(0, h / 2, w, h / 2), Paint()..color = const Color(0xFFD7141A));
        final tri = Path()
          ..moveTo(0, 0)
          ..lineTo(w * 0.48, h / 2)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(tri, Paint()..color = const Color(0xFF11457E));
        return;

      case 'KZ':
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = const Color(0xFF00AFCA),
        );
        canvas.drawCircle(
          Offset(w / 2, h / 2),
          h * 0.22,
          Paint()..color = const Color(0xFFFEC50C),
        );
        return;

      case 'BR':
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = const Color(0xFF009C3B),
        );
        final diamond = Path()
          ..moveTo(w / 2, h * 0.14)
          ..lineTo(w * 0.86, h / 2)
          ..lineTo(w / 2, h * 0.86)
          ..lineTo(w * 0.14, h / 2)
          ..close();
        canvas.drawPath(diamond, Paint()..color = const Color(0xFFFFDF00));
        canvas.drawCircle(
          Offset(w / 2, h / 2),
          h * 0.19,
          Paint()..color = const Color(0xFF002776),
        );
        return;

      case 'AL':
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = const Color(0xFFE41E20),
        );
        final eagle = Paint()..color = const Color(0xFF111111);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(w / 2, h / 2), width: w * 0.36, height: h * 0.44),
          eagle,
        );
        canvas.drawRect(
          Rect.fromCenter(center: Offset(w / 2, h * 0.44), width: w * 0.48, height: h * 0.14),
          eagle,
        );
        return;

      case 'IS':
        _paintNordicCross(
          canvas,
          size,
          bg: const Color(0xFF02529C),
          cross: const Color(0xFFFFFFFF),
          innerCross: const Color(0xFFDC1E35),
        );
        return;

      case 'KR':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawArc(
          Rect.fromCircle(center: Offset(w / 2, h / 2), radius: h * 0.27),
          math.pi,
          math.pi,
          true,
          Paint()..color = const Color(0xFFCD2E3A),
        );
        canvas.drawArc(
          Rect.fromCircle(center: Offset(w / 2, h / 2), radius: h * 0.27),
          0,
          math.pi,
          true,
          Paint()..color = const Color(0xFF0047A0),
        );
        return;

      case 'VN':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFDA251D));
        canvas.drawCircle(Offset(w / 2, h / 2), h * 0.22, Paint()..color = const Color(0xFFFFFF00));
        return;

      case 'CN':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFDE2910));
        canvas.drawCircle(Offset(w * 0.22, h * 0.30), h * 0.14, Paint()..color = const Color(0xFFFFDE00));
        return;

      case 'HK':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFDE2910));
        canvas.drawCircle(Offset(w / 2, h / 2), h * 0.22, Paint()..color = const Color(0xFFFFFFFF));
        return;

      case 'TW':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFFE0000));
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.50, h * 0.52), Paint()..color = const Color(0xFF000095));
        canvas.drawCircle(Offset(w * 0.25, h * 0.26), h * 0.13, Paint()..color = const Color(0xFFFFFFFF));
        return;

      case 'AU':
      case 'NZ':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF012169));
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.48, h * 0.50), Paint()..color = const Color(0xFF012169));
        canvas.drawRect(Rect.fromLTWH(0, h * 0.18, w * 0.48, h * 0.14), Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawRect(Rect.fromLTWH(w * 0.18, 0, w * 0.12, h * 0.50), Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawRect(Rect.fromLTWH(0, h * 0.21, w * 0.48, h * 0.08), Paint()..color = const Color(0xFFC8102E));
        canvas.drawRect(Rect.fromLTWH(w * 0.21, 0, w * 0.06, h * 0.50), Paint()..color = const Color(0xFFC8102E));
        final starColor = code == 'NZ' ? const Color(0xFFCC142B) : const Color(0xFFFFFFFF);
        canvas.drawCircle(Offset(w * 0.74, h * 0.34), h * 0.08, Paint()..color = starColor);
        canvas.drawCircle(Offset(w * 0.80, h * 0.64), h * 0.08, Paint()..color = starColor);
        canvas.drawCircle(Offset(w * 0.66, h * 0.72), h * 0.07, Paint()..color = starColor);
        return;

      case 'GR':
        final stripeH = h / 9.0;
        for (var i = 0; i < 9; i++) {
          canvas.drawRect(
            Rect.fromLTWH(0, i * stripeH, w, stripeH + 0.5),
            Paint()..color = i.isEven ? const Color(0xFF0D5EAF) : const Color(0xFFFFFFFF),
          );
        }
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.40, stripeH * 5), Paint()..color = const Color(0xFF0D5EAF));
        canvas.drawRect(Rect.fromLTWH(0, stripeH * 2, w * 0.40, stripeH), Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawRect(Rect.fromLTWH(w * 0.16, 0, w * 0.08, stripeH * 5), Paint()..color = const Color(0xFFFFFFFF));
        return;

      case 'PT':
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.40, h), Paint()..color = const Color(0xFF006600));
        canvas.drawRect(Rect.fromLTWH(w * 0.40, 0, w * 0.60, h), Paint()..color = const Color(0xFFFF0000));
        canvas.drawCircle(Offset(w * 0.40, h / 2), h * 0.20, Paint()..color = const Color(0xFFFFCC00));
        return;

      case 'CY':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawOval(
          Rect.fromCenter(center: Offset(w / 2, h * 0.46), width: w * 0.42, height: h * 0.28),
          Paint()..color = const Color(0xFFD57800),
        );
        return;

      case 'GE':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFFFFFFF));
        final red = Paint()..color = const Color(0xFFFF0000);
        canvas.drawRect(Rect.fromLTWH(0, h * 0.40, w, h * 0.20), red);
        canvas.drawRect(Rect.fromLTWH(w * 0.42, 0, w * 0.16, h), red);
        return;

      case 'BY':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h * 0.67), Paint()..color = const Color(0xFFCE1720));
        canvas.drawRect(Rect.fromLTWH(0, h * 0.67, w, h * 0.33), Paint()..color = const Color(0xFF007C30));
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.14, h), Paint()..color = const Color(0xFFFFFFFF));
        return;

      case 'MY':
        final stripeH = h / 7.0;
        for (var i = 0; i < 7; i++) {
          canvas.drawRect(
            Rect.fromLTWH(0, i * stripeH, w, stripeH + 0.5),
            Paint()..color = i.isEven ? const Color(0xFFCC0001) : const Color(0xFFFFFFFF),
          );
        }
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.46, h * 0.54), Paint()..color = const Color(0xFF010066));
        canvas.drawCircle(Offset(w * 0.22, h * 0.27), h * 0.14, Paint()..color = const Color(0xFFFFCC00));
        return;

      case 'PH':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h / 2), Paint()..color = const Color(0xFF0038A8));
        canvas.drawRect(Rect.fromLTWH(0, h / 2, w, h / 2), Paint()..color = const Color(0xFFCE1126));
        final phTri = Path()
          ..moveTo(0, 0)
          ..lineTo(w * 0.44, h / 2)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(phTri, Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawCircle(Offset(w * 0.16, h / 2), h * 0.13, Paint()..color = const Color(0xFFFCD116));
        return;

      case 'CL':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h / 2), Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawRect(Rect.fromLTWH(0, h / 2, w, h / 2), Paint()..color = const Color(0xFFD52B1E));
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.36, h / 2), Paint()..color = const Color(0xFF0039A6));
        canvas.drawCircle(Offset(w * 0.18, h * 0.25), h * 0.10, Paint()..color = const Color(0xFFFFFFFF));
        return;

      case 'ZA':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h / 2), Paint()..color = const Color(0xFFE03C31));
        canvas.drawRect(Rect.fromLTWH(0, h / 2, w, h / 2), Paint()..color = const Color(0xFF001489));
        canvas.drawRect(Rect.fromLTWH(0, h * 0.38, w, h * 0.24), Paint()..color = const Color(0xFF007749));
        final zaTri = Path()
          ..moveTo(0, 0)
          ..lineTo(w * 0.36, h / 2)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(zaTri, Paint()..color = const Color(0xFF111111));
        return;

      case 'SA':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF006C35));
        canvas.drawRect(
          Rect.fromCenter(center: Offset(w / 2, h * 0.56), width: w * 0.56, height: h * 0.10),
          Paint()..color = const Color(0xFFFFFFFF),
        );
        return;

      case 'QA':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF8D1B3D));
        canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.32, h), Paint()..color = const Color(0xFFFFFFFF));
        return;

      case 'KW':
        final bandH = h / 3.0;
        canvas.drawRect(Rect.fromLTWH(0, 0, w, bandH + 0.5), Paint()..color = const Color(0xFF007A3D));
        canvas.drawRect(Rect.fromLTWH(0, bandH, w, bandH + 0.5), Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawRect(Rect.fromLTWH(0, bandH * 2, w, bandH + 0.5), Paint()..color = const Color(0xFFCE1126));
        final kwTrap = Path()
          ..moveTo(0, 0)
          ..lineTo(w * 0.26, bandH)
          ..lineTo(w * 0.26, bandH * 2)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(kwTrap, Paint()..color = const Color(0xFF111111));
        return;

      case 'BD':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF006A4E));
        canvas.drawCircle(Offset(w * 0.45, h / 2), h * 0.28, Paint()..color = const Color(0xFFF42A41));
        return;

      case 'MA':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFC1272D));
        canvas.drawCircle(Offset(w / 2, h / 2), h * 0.18, Paint()..color = const Color(0xFF006233));
        return;

      case 'TN':
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFE70013));
        canvas.drawCircle(Offset(w / 2, h / 2), h * 0.26, Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawCircle(Offset(w / 2, h / 2), h * 0.15, Paint()..color = const Color(0xFFE70013));
        return;
    }
  }

  static void _paintNordicCross(
    Canvas canvas,
    Size size, {
    required Color bg,
    required Color cross,
    Color? innerCross,
  }) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = bg);
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.38, w, h * 0.24),
      Paint()..color = cross,
    );
    canvas.drawRect(
      Rect.fromLTWH(w * 0.28, 0, w * 0.18, h),
      Paint()..color = cross,
    );
    if (innerCross != null) {
      canvas.drawRect(
        Rect.fromLTWH(0, h * 0.44, w, h * 0.12),
        Paint()..color = innerCross,
      );
      canvas.drawRect(
        Rect.fromLTWH(w * 0.32, 0, w * 0.10, h),
        Paint()..color = innerCross,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FlagPainter oldDelegate) =>
      oldDelegate.code != code;
}
