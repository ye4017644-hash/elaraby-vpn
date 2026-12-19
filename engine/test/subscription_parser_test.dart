import 'dart:convert';

import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser.dart';
import 'package:test/test.dart';

void main() {
  final fixedClockTime = DateTime.utc(2026, 12, 19, 18, 0, 0);
  var idCounter = 0;

  SubscriptionParser createParser() {
    idCounter = 0;
    return SubscriptionParser(
      idGenerator: () => 'sub-prof-${++idCounter}',
      clock: () => fixedClockTime,
    );
  }

  const dummyVless =
      'vless://00000000-0000-4000-8000-000000000001@node1.example.com:443'
      '?type=tcp&security=tls&sni=node1.example.com#Node%20One';
  const dummyTrojan =
      'trojan://dummy-pass-1@node2.example.com:8443'
      '?sni=node2.example.com#Node%20Two';
  const dummyHy2 =
      'hy2://dummy-hy2-pass@198.51.100.30:443?sni=hy2.example.com#Node%20Three';

  group('SubscriptionParser', () {
    test('parses plain-text subscription skipping blank lines and comments', () {
      final parser = createParser();
      const payload = '''
# Dummy subscription header

$dummyVless

# Another comment
$dummyTrojan
''';

      final result = parser.parse(payload, subscriptionId: 'sub-001');

      expect(result.profiles.length, 2);
      expect(result.errors, isEmpty);
      expect(result.skippedDuplicates, 0);

      expect(result.profiles[0].id, 'sub-prof-1');
      expect(result.profiles[0].source, ProfileSource.subscription);
      expect(result.profiles[0].subscriptionId, 'sub-001');
      expect(result.profiles[0].protocol, VpnProtocol.vless);
      expect(result.profiles[0].createdAt, fixedClockTime);

      expect(result.profiles[1].id, 'sub-prof-2');
      expect(result.profiles[1].protocol, VpnProtocol.trojan);
    });

    test('parses Base64-encoded (including line-wrapped) subscription', () {
      final parser = createParser();
      const plain = '$dummyVless\n# comment\n$dummyHy2\n';
      final encoded = base64Encode(utf8.encode(plain));
      // Simulate 40-char line wrapping common in subscription responses
      final wrapped = StringBuffer();
      for (var i = 0; i < encoded.length; i += 40) {
        final end = (i + 40 < encoded.length) ? i + 40 : encoded.length;
        wrapped.writeln(encoded.substring(i, end));
      }

      final result = parser.parse(wrapped.toString(), subscriptionId: 'sub-b64');

      expect(result.profiles.length, 2);
      expect(result.errors, isEmpty);
      expect(result.skippedDuplicates, 0);
      expect(result.profiles[0].protocol, VpnProtocol.vless);
      expect(result.profiles[1].protocol, VpnProtocol.hysteria2);
      expect(result.profiles[1].subscriptionId, 'sub-b64');
    });

    test('continues past corrupted lines and records only line number and code', () {
      final parser = createParser();
      const payload = '''
$dummyVless
wireguard://SECRET_KEY_VALUE@private.example.invalid:51820
not-even-a-uri-with-SECRET_TOKEN
$dummyTrojan
''';

      final result = parser.parse(payload);

      expect(result.profiles.length, 2);
      expect(result.errors.length, 2);

      expect(result.errors[0].lineNumber, 2);
      expect(result.errors[0].code, EngineErrorCode.unsupportedProtocol);
      expect(result.errors[0].field, 'protocol');
      expect(result.errors[0].toString(), isNot(contains('SECRET_KEY_VALUE')));
      expect(
        result.errors[0].toString(),
        isNot(contains('private.example.invalid')),
      );

      expect(result.errors[1].lineNumber, 3);
      expect(result.errors[1].code, EngineErrorCode.invalidUri);
      expect(result.errors[1].toString(), isNot(contains('SECRET_TOKEN')));
    });

    test('skips connection-equivalent duplicates and keeps the first profile', () {
      final parser = createParser();
      const duplicateVlessDifferentMeta =
          'vless://00000000-0000-4000-8000-000000000001@NODE1.EXAMPLE.COM.:443'
          '?type=tcp&security=tls&sni=node1.example.com#Renamed%20Duplicate';

      const payload = '''
$dummyVless
$duplicateVlessDifferentMeta
$dummyTrojan
$dummyTrojan
''';

      final result = parser.parse(payload);

      expect(result.profiles.length, 2);
      expect(result.profiles[0].name, 'Node One');
      expect(result.profiles[1].name, 'Node Two');
      expect(result.skippedDuplicates, 2);
      expect(result.errors, isEmpty);
    });

    test('throws emptySubscription only when payload has no readable lines', () {
      final parser = createParser();

      expect(
        () => parser.parse('   \n\t\n  '),
        throwsA(
          const EngineException(
            EngineErrorCode.emptySubscription,
            field: 'subscription',
          ),
        ),
      );

      expect(
        () => parser.parse('# Only comment 1\n\n# Only comment 2\n'),
        throwsA(
          const EngineException(
            EngineErrorCode.emptySubscription,
            field: 'subscription',
          ),
        ),
      );
    });

    test('returns errors instead of emptySubscription when all lines are invalid', () {
      final parser = createParser();
      const payload = '# Header\ninvalid-line-one\ninvalid-line-two';

      final result = parser.parse(payload);

      expect(result.profiles, isEmpty);
      expect(result.errors.length, 2);
      expect(result.errors[0].lineNumber, 2);
      expect(result.errors[1].lineNumber, 3);
    });

    test('rejects subscription exceeding maxSubscriptionBytes', () {
      final parser = createParser();
      final oversized = 'a' * (ParserLimits.maxSubscriptionBytes + 1);

      expect(
        () => parser.parse(oversized),
        throwsA(
          const EngineException(
            EngineErrorCode.inputTooLarge,
            field: 'subscription',
          ),
        ),
      );
    });

    test('rejects subscription exceeding maxSubscriptionLines', () {
      final parser = createParser();
      final tooManyLines = List<String>.filled(
        ParserLimits.maxSubscriptionLines + 1,
        '# c',
      ).join('\n');

      expect(
        () => parser.parse(tooManyLines),
        throwsA(
          const EngineException(
            EngineErrorCode.inputTooLarge,
            field: 'subscription',
          ),
        ),
      );
    });

    test('SubscriptionParseResult.toString() prints counts only without sensitive data', () {
      final parser = createParser();
      final result = parser.parse('$dummyVless\ninvalid-secret-line\n$dummyVless');
      final text = result.toString();

      expect(text, 'SubscriptionParseResult(validCount: 1, errorCount: 1, skippedDuplicates: 1)');
      expect(text, isNot(contains('node1.example.com')));
      expect(text, isNot(contains('Node One')));
      expect(text, isNot(contains('invalid-secret-line')));
    });
  });
}