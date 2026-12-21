import 'dart:io';

import 'package:elaraby_app/core/external_ip_checker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('returns valid IPv4 address from plain text response', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((HttpRequest req) {
      req.response
        ..statusCode = HttpStatus.ok
        ..write('198.51.100.42\n');
      req.response.close();
    });

    final checker = ExternalIpChecker(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/'),
    );

    final ip = await checker.fetchExternalIp();
    expect(ip, '198.51.100.42');
  });

  test('returns valid IPv6 address from plain text response', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((HttpRequest req) {
      req.response
        ..statusCode = HttpStatus.ok
        ..write('2001:db8::10');
      req.response.close();
    });

    final checker = ExternalIpChecker(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/'),
    );

    final ip = await checker.fetchExternalIp();
    expect(ip, '2001:db8::10');
  });

  test('rejects non-IP response body with invalidResponse', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((HttpRequest req) {
      req.response
        ..statusCode = HttpStatus.ok
        ..write('<html>not-an-ip</html>');
      req.response.close();
    });

    final checker = ExternalIpChecker(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/'),
    );

    await expectLater(
      checker.fetchExternalIp(),
      throwsA(
        predicate<ExternalIpCheckException>(
          (e) => e.failure == ExternalIpCheckFailure.invalidResponse,
        ),
      ),
    );
  });

  test('rejects non-200 HTTP status with invalidResponse', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((HttpRequest req) {
      req.response
        ..statusCode = HttpStatus.serviceUnavailable
        ..write('198.51.100.42');
      req.response.close();
    });

    final checker = ExternalIpChecker(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/'),
    );

    await expectLater(
      checker.fetchExternalIp(),
      throwsA(
        predicate<ExternalIpCheckException>(
          (e) => e.failure == ExternalIpCheckFailure.invalidResponse,
        ),
      ),
    );
  });

  test('throws timeout when endpoint does not respond in time', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((HttpRequest req) {
      // Intentionally do not respond.
    });

    final checker = ExternalIpChecker(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/'),
      timeout: const Duration(milliseconds: 100),
    );

    await expectLater(
      checker.fetchExternalIp(),
      throwsA(
        predicate<ExternalIpCheckException>(
          (e) => e.failure == ExternalIpCheckFailure.timeout,
        ),
      ),
    );
  });
}