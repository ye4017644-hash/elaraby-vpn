import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

enum SubscriptionFetchErrorCode { invalidUrl, responseTooLarge, fetchFailed }

class SubscriptionFetchException implements Exception {
  const SubscriptionFetchException(this.code, {this.statusCode});

  final SubscriptionFetchErrorCode code;
  final int? statusCode;

  @override
  String toString() {
    if (statusCode != null) {
      return 'SubscriptionFetchException(${code.name}, $statusCode)';
    }
    return 'SubscriptionFetchException(${code.name})';
  }
}

/// HTTPS-only subscription downloader with strict redirect, timeout, and size limits.
///
/// Security invariants:
/// - Rejects non-HTTPS URLs and any HTTPS-to-HTTP redirect downgrade.
/// - Never logs URLs, headers, response bodies, or raw socket exceptions.
class SubscriptionFetcher {
  const SubscriptionFetcher({
    this.timeout = defaultTimeout,
    this.maxBytes = defaultMaxBytes,
    this.maxRedirects = defaultMaxRedirects,
    this.userAgent = defaultUserAgent,
    HttpClient Function()? httpClientFactory,
  }) : _httpClientFactory = httpClientFactory;

  static const Duration defaultTimeout = Duration(seconds: 15);
  static const int defaultMaxBytes = 2 * 1024 * 1024;
  static const int defaultMaxRedirects = 5;
  static const String defaultUserAgent = 'v2rayN/7.25.6';
  static const String defaultAcceptHeader = 'text/plain, */*';

  final Duration timeout;
  final int maxBytes;
  final int maxRedirects;
  final String userAgent;
  final HttpClient Function()? _httpClientFactory;

  /// Returns `true` when [rawUrl] is a valid HTTPS URL suitable for subscription fetch.
  static bool isValidHttpsUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    return uri != null && _isValidHttpsUri(uri);
  }

  /// Parses and validates [rawUrl] as an HTTPS URL or throws [SubscriptionFetchException].
  static Uri validateUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !_isValidHttpsUri(uri)) {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.invalidUrl,
      );
    }
    return uri;
  }

  /// Downloads the raw subscription payload from [rawUrl] over HTTPS.
  Future<String> fetch(String rawUrl) async {
    var currentUri = validateUrl(rawUrl);
    final client = _httpClientFactory?.call() ?? HttpClient();
    client.connectionTimeout = timeout;

    try {
      for (
        var redirectCount = 0;
        redirectCount <= maxRedirects;
        redirectCount++
      ) {
        final request = await client.getUrl(currentUri).timeout(timeout);
        request.followRedirects = false;
        request.headers.set(HttpHeaders.userAgentHeader, userAgent);
        request.headers.set(HttpHeaders.acceptHeader, defaultAcceptHeader);

        final response = await request.close().timeout(timeout);

        if (_isRedirectStatus(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          await response.listen((_) {}).cancel();

          if (location == null ||
              location.trim().isEmpty ||
              redirectCount == maxRedirects) {
            throw const SubscriptionFetchException(
              SubscriptionFetchErrorCode.fetchFailed,
            );
          }

          final nextUri = currentUri.resolve(location.trim());
          if (!_isValidHttpsUri(nextUri)) {
            throw const SubscriptionFetchException(
              SubscriptionFetchErrorCode.invalidUrl,
            );
          }
          currentUri = nextUri;
          continue;
        }

        if (response.statusCode < 200 || response.statusCode >= 300) {
          await response.listen((_) {}).cancel();
          throw SubscriptionFetchException(
            SubscriptionFetchErrorCode.fetchFailed,
            statusCode: response.statusCode,
          );
        }

        if (response.contentLength > maxBytes) {
          await response.listen((_) {}).cancel();
          throw const SubscriptionFetchException(
            SubscriptionFetchErrorCode.responseTooLarge,
          );
        }

        final buffer = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(timeout)) {
          if (buffer.length + chunk.length > maxBytes) {
            throw const SubscriptionFetchException(
              SubscriptionFetchErrorCode.responseTooLarge,
            );
          }
          buffer.add(chunk);
        }

        return utf8.decode(buffer.takeBytes(), allowMalformed: true);
      }

      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
      );
    } on SubscriptionFetchException {
      rethrow;
    } catch (_) {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
      );
    } finally {
      client.close(force: true);
    }
  }

  static bool _isValidHttpsUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https') {
      return false;
    }
    if (uri.host.trim().isEmpty) {
      return false;
    }
    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) {
      return false;
    }
    return true;
  }

  static bool _isRedirectStatus(int statusCode) {
    return statusCode == HttpStatus.movedPermanently ||
        statusCode == HttpStatus.found ||
        statusCode == HttpStatus.seeOther ||
        statusCode == HttpStatus.temporaryRedirect ||
        statusCode == HttpStatus.permanentRedirect;
  }
}
