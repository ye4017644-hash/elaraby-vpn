import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:elaraby_engine/models/models.dart';

enum SubscriptionFetchErrorCode { invalidUrl, responseTooLarge, fetchFailed }

/// High-level network stage where a subscription fetch failed.
enum SubscriptionFetchStage { dns, tcp, tls, http }

/// Real device and OS metadata sent alongside `x-hwid` only when the user has
/// explicitly opted in to sending device identification with subscriptions.
class SubscriptionDeviceMetadata {
  const SubscriptionDeviceMetadata({
    required this.deviceOs,
    required this.osVersion,
    required this.deviceModel,
  });

  final String deviceOs;
  final String osVersion;
  final String deviceModel;
}

/// Raw subscription payload plus optional usage metadata reported by the
/// provider in the `subscription-userinfo` response header.
class SubscriptionFetchResult {
  const SubscriptionFetchResult({required this.body, this.usage});

  final String body;
  final SubscriptionUsage? usage;
}

class SubscriptionFetchException implements Exception {
  const SubscriptionFetchException(this.code, {this.statusCode, this.stage});

  final SubscriptionFetchErrorCode code;
  final int? statusCode;
  final SubscriptionFetchStage? stage;

  @override
  String toString() {
    final parts = <String>[code.name];
    if (stage != null) {
      parts.add(stage!.name);
    }
    if (statusCode != null) {
      parts.add('$statusCode');
    }
    return 'SubscriptionFetchException(${parts.join(', ')})';
  }
}

typedef SubscriptionHostLookup = Future<List<InternetAddress>> Function(
  String host,
);

/// HTTPS-only subscription downloader with strict redirect, timeout, and size limits.
///
/// Security invariants:
/// - Rejects non-HTTPS URLs and any HTTPS-to-HTTP redirect downgrade.
/// - Sends the honest app User-Agent and Accept header; sends `x-hwid` and real
///   device/OS metadata (`x-device-os`, `x-ver-os`, `x-device-model`) only when
///   explicitly opted in (never impersonates third-party clients).
/// - Parses `subscription-userinfo` usage/expiry metadata when the provider
///   sends it; never invents values when it is absent.
/// - Classifies transport failures (`dns` / `tcp` / `tls` / `http`) by running
///   a bounded DNS lookup only after a transport error, never before a request.
/// - Never logs URLs, headers, response bodies, or raw socket/TLS exceptions.
class SubscriptionFetcher {
  const SubscriptionFetcher({
    this.timeout = defaultTimeout,
    this.maxBytes = defaultMaxBytes,
    this.maxRedirects = defaultMaxRedirects,
    this.userAgent = defaultUserAgent,
    HttpClient Function()? httpClientFactory,
    SubscriptionHostLookup? hostLookup,
  }) : _httpClientFactory = httpClientFactory,
       _hostLookup = hostLookup;

  static const Duration defaultTimeout = Duration(seconds: 15);
  static const Duration _maxDnsLookupTimeout = Duration(seconds: 3);
  static const int defaultMaxBytes = 2 * 1024 * 1024;
  static const int defaultMaxRedirects = 5;
  static const String defaultUserAgent = 'ELARABY-VPN/0.1.0';
  static const String defaultAcceptHeader = 'text/plain, */*';
  static const String hwidHeader = 'x-hwid';
  static const String deviceOsHeader = 'x-device-os';
  static const String osVersionHeader = 'x-ver-os';
  static const String deviceModelHeader = 'x-device-model';
  static const String userInfoHeader = 'subscription-userinfo';

  final Duration timeout;
  final int maxBytes;
  final int maxRedirects;
  final String userAgent;
  final HttpClient Function()? _httpClientFactory;
  final SubscriptionHostLookup? _hostLookup;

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

  /// Parses a `subscription-userinfo` header value such as
  /// `upload=123; download=456; total=1000; expire=1735689600`.
  ///
  /// Returns null when the header is absent or carries no usable values.
  /// `expire=0` is treated as "no expiry reported", matching common panels.
  static SubscriptionUsage? parseUserInfoHeader(String? rawHeader) {
    if (rawHeader == null || rawHeader.trim().isEmpty) {
      return null;
    }

    int? uploadBytes;
    int? downloadBytes;
    int? totalBytes;
    DateTime? expireAt;

    for (final part in rawHeader.split(';')) {
      final separator = part.indexOf('=');
      if (separator <= 0) continue;
      final key = part.substring(0, separator).trim().toLowerCase();
      final value = int.tryParse(part.substring(separator + 1).trim());
      if (value == null || value < 0) continue;

      switch (key) {
        case 'upload':
          uploadBytes = value;
        case 'download':
          downloadBytes = value;
        case 'total':
          totalBytes = value;
        case 'expire':
          if (value > 0) {
            expireAt = DateTime.fromMillisecondsSinceEpoch(
              value * 1000,
              isUtc: true,
            );
          }
      }
    }

    final usage = SubscriptionUsage(
      uploadBytes: uploadBytes,
      downloadBytes: downloadBytes,
      totalBytes: totalBytes,
      expireAt: expireAt,
    );
    return usage.hasAnyData ? usage : null;
  }

  /// Downloads the raw subscription payload from [rawUrl] over HTTPS.
  Future<String> fetch(
    String rawUrl, {
    String? deviceId,
    SubscriptionDeviceMetadata? deviceMetadata,
  }) async {
    final result = await fetchWithUsage(
      rawUrl,
      deviceId: deviceId,
      deviceMetadata: deviceMetadata,
    );
    return result.body;
  }

  /// Downloads the subscription payload and any provider-reported usage
  /// metadata from [rawUrl] over HTTPS.
  ///
  /// When [deviceId] is provided and non-empty, sends it as `x-hwid` (alongside
  /// any non-empty [deviceMetadata] fields) on the initial request and every
  /// valid HTTPS redirect hop.
  Future<SubscriptionFetchResult> fetchWithUsage(
    String rawUrl, {
    String? deviceId,
    SubscriptionDeviceMetadata? deviceMetadata,
  }) async {
    var currentUri = validateUrl(rawUrl);
    final normalizedDeviceId = deviceId?.trim();
    final hasDeviceId =
        normalizedDeviceId != null && normalizedDeviceId.isNotEmpty;

    final normalizedDeviceOs = deviceMetadata?.deviceOs.trim();
    final normalizedOsVersion = deviceMetadata?.osVersion.trim();
    final normalizedDeviceModel = deviceMetadata?.deviceModel.trim();

    final client = _httpClientFactory?.call() ?? HttpClient();
    client.connectionTimeout = timeout;

    var headersReceived = false;

    try {
      for (
        var redirectCount = 0;
        redirectCount <= maxRedirects;
        redirectCount++
      ) {
        headersReceived = false;

        final request = await client.getUrl(currentUri).timeout(timeout);
        request.followRedirects = false;
        request.headers.set(HttpHeaders.userAgentHeader, userAgent);
        request.headers.set(HttpHeaders.acceptHeader, defaultAcceptHeader);
        if (hasDeviceId) {
          request.headers.set(hwidHeader, normalizedDeviceId);
          if (normalizedDeviceOs != null && normalizedDeviceOs.isNotEmpty) {
            request.headers.set(deviceOsHeader, normalizedDeviceOs);
          }
          if (normalizedOsVersion != null && normalizedOsVersion.isNotEmpty) {
            request.headers.set(osVersionHeader, normalizedOsVersion);
          }
          if (normalizedDeviceModel != null &&
              normalizedDeviceModel.isNotEmpty) {
            request.headers.set(deviceModelHeader, normalizedDeviceModel);
          }
        }

        final response = await request.close().timeout(timeout);
        headersReceived = true;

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
            stage: SubscriptionFetchStage.http,
          );
        }

        if (response.contentLength > maxBytes) {
          await response.listen((_) {}).cancel();
          throw const SubscriptionFetchException(
            SubscriptionFetchErrorCode.responseTooLarge,
          );
        }

        final usage = parseUserInfoHeader(
          response.headers.value(userInfoHeader),
        );

        final buffer = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(timeout)) {
          if (buffer.length + chunk.length > maxBytes) {
            throw const SubscriptionFetchException(
              SubscriptionFetchErrorCode.responseTooLarge,
            );
          }
          buffer.add(chunk);
        }

        return SubscriptionFetchResult(
          body: utf8.decode(buffer.takeBytes(), allowMalformed: true),
          usage: usage,
        );
      }

      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
      );
    } on SubscriptionFetchException {
      rethrow;
    } on TlsException {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: SubscriptionFetchStage.tls,
      );
    } on SocketException {
      final stage = headersReceived
          ? SubscriptionFetchStage.tcp
          : await _classifyTransportFailure(currentUri);
      throw SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: stage,
      );
    } on TimeoutException {
      final stage = headersReceived
          ? SubscriptionFetchStage.tcp
          : await _classifyTransportFailure(currentUri);
      throw SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: stage,
      );
    } on HttpException {
      final stage = headersReceived
          ? SubscriptionFetchStage.tcp
          : await _classifyTransportFailure(currentUri);
      throw SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: stage,
      );
    } catch (_) {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<SubscriptionFetchStage> _classifyTransportFailure(Uri uri) async {
    var host = uri.host.trim();
    if (host.startsWith('[') && host.endsWith(']') && host.length >= 2) {
      host = host.substring(1, host.length - 1);
    }
    if (host.isEmpty) {
      return SubscriptionFetchStage.dns;
    }
    if (InternetAddress.tryParse(host) != null) {
      return SubscriptionFetchStage.tcp;
    }

    final lookupTimeout = timeout < _maxDnsLookupTimeout
        ? timeout
        : _maxDnsLookupTimeout;
    final lookup = _hostLookup ?? InternetAddress.lookup;

    try {
      final addresses = await lookup(host).timeout(lookupTimeout);
      if (addresses.isEmpty) {
        return SubscriptionFetchStage.dns;
      }
      return SubscriptionFetchStage.tcp;
    } catch (_) {
      return SubscriptionFetchStage.dns;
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
