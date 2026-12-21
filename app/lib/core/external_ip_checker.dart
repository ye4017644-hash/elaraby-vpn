import 'dart:async';
import 'dart:convert';
import 'dart:io';

enum ExternalIpCheckFailure {
  timeout,
  networkError,
  invalidResponse,
}

class ExternalIpCheckException implements Exception {
  const ExternalIpCheckException(this.failure);

  final ExternalIpCheckFailure failure;

  @override
  String toString() => 'ExternalIpCheckException(${failure.name})';
}

/// On-demand external IP checker for the temporary 4d real-device smoke test.
///
/// Privacy invariants:
/// - Invoked strictly on explicit user button press (never automatic/background).
/// - Uses HTTPS (`https://api.ipify.org`) returning plain IP text only.
/// - Never logs or persists the returned IP address.
class ExternalIpChecker {
  ExternalIpChecker({
    Uri? endpoint,
    this.timeout = const Duration(seconds: 10),
    HttpClient Function()? httpClientFactory,
  })  : endpoint = endpoint ?? defaultEndpoint,
        _httpClientFactory = httpClientFactory ?? HttpClient.new;

  static final Uri defaultEndpoint = Uri.parse('https://api.ipify.org');
  static const int _maxResponseBytes = 128;

  final Uri endpoint;
  final Duration timeout;
  final HttpClient Function() _httpClientFactory;

  Future<String> fetchExternalIp() async {
    final client = _httpClientFactory();
    client.connectionTimeout = timeout;

    try {
      final request = await client.getUrl(endpoint).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'text/plain');

      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw const ExternalIpCheckException(
          ExternalIpCheckFailure.invalidResponse,
        );
      }

      final bytes = <int>[];
      await for (final chunk in response.timeout(timeout)) {
        if (bytes.length + chunk.length > _maxResponseBytes) {
          throw const ExternalIpCheckException(
            ExternalIpCheckFailure.invalidResponse,
          );
        }
        bytes.addAll(chunk);
      }

      final text = utf8.decode(bytes, allowMalformed: false).trim();
      final parsedIp = InternetAddress.tryParse(text);
      if (parsedIp == null) {
        throw const ExternalIpCheckException(
          ExternalIpCheckFailure.invalidResponse,
        );
      }

      return parsedIp.address;
    } on ExternalIpCheckException {
      rethrow;
    } on TimeoutException {
      throw const ExternalIpCheckException(ExternalIpCheckFailure.timeout);
    } on FormatException {
      throw const ExternalIpCheckException(
        ExternalIpCheckFailure.invalidResponse,
      );
    } catch (_) {
      throw const ExternalIpCheckException(ExternalIpCheckFailure.networkError);
    } finally {
      client.close(force: true);
    }
  }
}