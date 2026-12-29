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

typedef SubscriptionDohResolver = Future<List<InternetAddress>> Function(
  String host,
);

class _HopResponse {
  const _HopResponse.redirect(this.redirectUri) : result = null;

  const _HopResponse.complete(this.result) : redirectUri = null;

  final Uri? redirectUri;
  final SubscriptionFetchResult? result;
}

/// HTTPS-only subscription downloader with strict redirect, timeout, and size limits.
///
/// Security invariants:
/// - Rejects non-HTTPS URLs and any HTTPS-to-HTTP redirect downgrade.
/// - Sends the honest app User-Agent and Accept header; sends `x-hwid` and real
///   device/OS metadata (`x-device-os`, `x-ver-os`, `x-device-model`) only when
///   explicitly opted in (never impersonates third-party clients).
/// - Parses `subscription-userinfo` usage/expiry metadata when the provider
///   sends it; never invents values when it is absent.
/// - On DNS failure only, retries via HTTPS DoH (`1.1.1.1`, then `8.8.8.8`)
///   sending only the domain name (never the full URL, path, token, or `x-hwid`),
///   rejects all non-public/private/reserved IPv4 & IPv6 answers, and connects
///   to the resolved public IP via `SecureSocket.secure(..., host: uri.host)`
///   with strict TLS certificate and hostname verification.
/// - Never logs URLs, domains, headers, response bodies, or raw socket/TLS errors.
class SubscriptionFetcher {
  const SubscriptionFetcher({
    this.timeout = defaultTimeout,
    this.maxBytes = defaultMaxBytes,
    this.maxRedirects = defaultMaxRedirects,
    this.userAgent = defaultUserAgent,
    HttpClient Function()? httpClientFactory,
    SubscriptionHostLookup? hostLookup,
    SubscriptionDohResolver? dohResolver,
  }) : _httpClientFactory = httpClientFactory,
       _hostLookup = hostLookup,
       _dohResolver = dohResolver;

  static const Duration defaultTimeout = Duration(seconds: 15);
  static const Duration _maxDnsLookupTimeout = Duration(seconds: 3);
  static const Duration _dohTimeout = Duration(seconds: 4);
  static const int _dohMaxBytes = 16 * 1024;
  static const int _maxHeaderBytes = 64 * 1024;
  static const int _maxDohCandidateAddresses = 2;
  static const int defaultMaxBytes = 2 * 1024 * 1024;
  static const int defaultMaxRedirects = 5;
  static const String defaultUserAgent = 'ELARABY-VPN/0.1.0';
  static const String defaultAcceptHeader = 'text/plain, */*';
  static const String hwidHeader = 'x-hwid';
  static const String deviceOsHeader = 'x-device-os';
  static const String osVersionHeader = 'x-ver-os';
  static const String deviceModelHeader = 'x-device-model';
  static const String userInfoHeader = 'subscription-userinfo';

  static final List<Uri> _dohEndpoints = <Uri>[
    Uri.parse('https://1.1.1.1/dns-query'),
    Uri.parse('https://8.8.8.8/resolve'),
  ];

  final Duration timeout;
  final int maxBytes;
  final int maxRedirects;
  final String userAgent;
  final HttpClient Function()? _httpClientFactory;
  final SubscriptionHostLookup? _hostLookup;
  final SubscriptionDohResolver? _dohResolver;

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

    for (
      var redirectCount = 0;
      redirectCount <= maxRedirects;
      redirectCount++
    ) {
      final hop = await _fetchHopWithDnsFallback(
        currentUri: currentUri,
        redirectCount: redirectCount,
        deviceId: hasDeviceId ? normalizedDeviceId : null,
        deviceOs: normalizedDeviceOs,
        osVersion: normalizedOsVersion,
        deviceModel: normalizedDeviceModel,
      );

      if (hop.result != null) {
        return hop.result!;
      }
      currentUri = hop.redirectUri!;
    }

    throw const SubscriptionFetchException(
      SubscriptionFetchErrorCode.fetchFailed,
    );
  }

  Future<_HopResponse> _fetchHopWithDnsFallback({
    required Uri currentUri,
    required int redirectCount,
    required String? deviceId,
    required String? deviceOs,
    required String? osVersion,
    required String? deviceModel,
  }) async {
    try {
      return await _executeSingleHop(
        currentUri: currentUri,
        redirectCount: redirectCount,
        deviceId: deviceId,
        deviceOs: deviceOs,
        osVersion: osVersion,
        deviceModel: deviceModel,
      );
    } on SubscriptionFetchException catch (e) {
      if (e.code != SubscriptionFetchErrorCode.fetchFailed ||
          e.stage != SubscriptionFetchStage.dns) {
        rethrow;
      }

      final host = _normalizeHost(currentUri.host);
      if (host.isEmpty || InternetAddress.tryParse(host) != null) {
        rethrow;
      }

      final resolvedAddresses = await _resolveHostViaDoh(host);
      if (resolvedAddresses.isEmpty) {
        rethrow;
      }

      SubscriptionFetchException? lastError;
      final candidates = resolvedAddresses.take(_maxDohCandidateAddresses);
      for (final address in candidates) {
        try {
          return await _executePinnedHttpsHop(
            currentUri: currentUri,
            redirectCount: redirectCount,
            pinnedAddress: address,
            deviceId: deviceId,
            deviceOs: deviceOs,
            osVersion: osVersion,
            deviceModel: deviceModel,
          );
        } on SubscriptionFetchException catch (retryError) {
          if (retryError.code != SubscriptionFetchErrorCode.fetchFailed ||
              retryError.stage == SubscriptionFetchStage.tls ||
              retryError.stage == SubscriptionFetchStage.http) {
            rethrow;
          }
          lastError = retryError;
        }
      }

      throw lastError ?? e;
    }
  }

  Future<_HopResponse> _executeSingleHop({
    required Uri currentUri,
    required int redirectCount,
    required String? deviceId,
    required String? deviceOs,
    required String? osVersion,
    required String? deviceModel,
  }) async {
    final client = _httpClientFactory?.call() ?? HttpClient();
    client.connectionTimeout = timeout;

    var headersReceived = false;

    try {
      final request = await client.getUrl(currentUri).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.acceptHeader, defaultAcceptHeader);
      if (deviceId != null) {
        request.headers.set(hwidHeader, deviceId);
        if (deviceOs != null && deviceOs.isNotEmpty) {
          request.headers.set(deviceOsHeader, deviceOs);
        }
        if (osVersion != null && osVersion.isNotEmpty) {
          request.headers.set(osVersionHeader, osVersion);
        }
        if (deviceModel != null && deviceModel.isNotEmpty) {
          request.headers.set(deviceModelHeader, deviceModel);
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
        return _HopResponse.redirect(nextUri);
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

      final usage = parseUserInfoHeader(response.headers.value(userInfoHeader));

      final buffer = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(timeout)) {
        if (buffer.length + chunk.length > maxBytes) {
          throw const SubscriptionFetchException(
            SubscriptionFetchErrorCode.responseTooLarge,
          );
        }
        buffer.add(chunk);
      }

      return _HopResponse.complete(
        SubscriptionFetchResult(
          body: utf8.decode(buffer.takeBytes(), allowMalformed: true),
          usage: usage,
        ),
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

  /// Connects directly to [pinnedAddress] over TCP, immediately upgrades to TLS
  /// with SNI and strict certificate hostname verification against
  /// [currentUri.host], and performs a bounded HTTP/1.1 GET request.
  Future<_HopResponse> _executePinnedHttpsHop({
    required Uri currentUri,
    required int redirectCount,
    required InternetAddress pinnedAddress,
    required String? deviceId,
    required String? deviceOs,
    required String? osVersion,
    required String? deviceModel,
  }) async {
    Socket? rawSocket;
    SecureSocket? secureSocket;

    try {
      final port = currentUri.hasPort ? currentUri.port : 443;
      rawSocket = await Socket.connect(pinnedAddress, port, timeout: timeout);
      secureSocket = await SecureSocket.secure(
        rawSocket,
        host: currentUri.host,
      ).timeout(timeout);
      rawSocket = null;

      final requestTarget = _formatRequestTarget(currentUri);
      final hostHeader = currentUri.hasPort && currentUri.port != 443
          ? '${currentUri.host}:${currentUri.port}'
          : currentUri.host;

      final requestLines = StringBuffer()
        ..write('GET $requestTarget HTTP/1.1\r\n')
        ..write('Host: ${_sanitizeHeaderValue(hostHeader)}\r\n')
        ..write('User-Agent: ${_sanitizeHeaderValue(userAgent)}\r\n')
        ..write('Accept: $defaultAcceptHeader\r\n')
        ..write('Accept-Encoding: identity\r\n')
        ..write('Connection: close\r\n');

      if (deviceId != null) {
        requestLines.write(
          '$hwidHeader: ${_sanitizeHeaderValue(deviceId)}\r\n',
        );
        if (deviceOs != null && deviceOs.isNotEmpty) {
          requestLines.write(
            '$deviceOsHeader: ${_sanitizeHeaderValue(deviceOs)}\r\n',
          );
        }
        if (osVersion != null && osVersion.isNotEmpty) {
          requestLines.write(
            '$osVersionHeader: ${_sanitizeHeaderValue(osVersion)}\r\n',
          );
        }
        if (deviceModel != null && deviceModel.isNotEmpty) {
          requestLines.write(
            '$deviceModelHeader: ${_sanitizeHeaderValue(deviceModel)}\r\n',
          );
        }
      }
      requestLines.write('\r\n');

      secureSocket.add(utf8.encode(requestLines.toString()));
      await secureSocket.flush().timeout(timeout);

      return await _readPinnedHttpResponse(
        socket: secureSocket,
        currentUri: currentUri,
        redirectCount: redirectCount,
      );
    } on SubscriptionFetchException {
      rethrow;
    } on TlsException {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: SubscriptionFetchStage.tls,
      );
    } on SocketException {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: SubscriptionFetchStage.tcp,
      );
    } on TimeoutException {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: SubscriptionFetchStage.tcp,
      );
    } on HttpException {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: SubscriptionFetchStage.tcp,
      );
    } catch (_) {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
      );
    } finally {
      secureSocket?.destroy();
      rawSocket?.destroy();
    }
  }

  Future<_HopResponse> _readPinnedHttpResponse({
    required SecureSocket socket,
    required Uri currentUri,
    required int redirectCount,
  }) async {
    final iterator = StreamIterator<Uint8List>(socket.timeout(timeout));
    try {
      final headerBuffer = BytesBuilder(copy: false);
      var headerEndIndex = -1;

      while (await iterator.moveNext()) {
        headerBuffer.add(iterator.current);
        final currentBytes = headerBuffer.toBytes();
        headerEndIndex = _indexOfHeaderTerminator(currentBytes);
        if (headerEndIndex != -1) {
          final headerBytes = Uint8List.sublistView(
            currentBytes,
            0,
            headerEndIndex,
          );
          final initialBody = Uint8List.sublistView(
            currentBytes,
            headerEndIndex + 4,
          );
          return await _parsePinnedHttpResponse(
            headerBytes: headerBytes,
            initialBody: initialBody,
            iterator: iterator,
            currentUri: currentUri,
            redirectCount: redirectCount,
          );
        }
        if (currentBytes.length > _maxHeaderBytes) {
          throw const SubscriptionFetchException(
            SubscriptionFetchErrorCode.fetchFailed,
            stage: SubscriptionFetchStage.http,
          );
        }
      }

      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: SubscriptionFetchStage.tcp,
      );
    } finally {
      await iterator.cancel();
    }
  }

  Future<_HopResponse> _parsePinnedHttpResponse({
    required Uint8List headerBytes,
    required Uint8List initialBody,
    required StreamIterator<Uint8List> iterator,
    required Uri currentUri,
    required int redirectCount,
  }) async {
    final headerText = latin1.decode(headerBytes, allowInvalid: true);
    final lines = headerText.split('\r\n');
    if (lines.isEmpty) {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: SubscriptionFetchStage.http,
      );
    }

    final statusParts = lines.first.split(' ');
    if (statusParts.length < 2 || !statusParts.first.startsWith('HTTP/')) {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: SubscriptionFetchStage.http,
      );
    }
    final statusCode = int.tryParse(statusParts[1]);
    if (statusCode == null) {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: SubscriptionFetchStage.http,
      );
    }

    final headers = <String, String>{};
    for (var i = 1; i < lines.length; i++) {
      final line = lines[i];
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final name = line.substring(0, colon).trim().toLowerCase();
      final value = line.substring(colon + 1).trim();
      headers[name] = value;
    }

    if (_isRedirectStatus(statusCode)) {
      final location = headers[HttpHeaders.locationHeader];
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
      return _HopResponse.redirect(nextUri);
    }

    if (statusCode < 200 || statusCode >= 300) {
      throw SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        statusCode: statusCode,
        stage: SubscriptionFetchStage.http,
      );
    }

    final contentLengthHeader = headers[HttpHeaders.contentLengthHeader];
    final contentLength = contentLengthHeader != null
        ? int.tryParse(contentLengthHeader)
        : null;
    if (contentLength != null && contentLength > maxBytes) {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.responseTooLarge,
      );
    }

    final transferEncoding =
        headers[HttpHeaders.transferEncodingHeader]?.toLowerCase() ?? '';
    final isChunked = transferEncoding.contains('chunked');

    Uint8List rawBody;
    if (isChunked) {
      rawBody = await _readChunkedBody(initialBody, iterator);
    } else if (contentLength != null && contentLength >= 0) {
      rawBody = await _readFixedLengthBody(
        initialBody,
        iterator,
        contentLength,
      );
    } else {
      rawBody = await _readBodyUntilEof(initialBody, iterator);
    }

    final contentEncoding =
        headers[HttpHeaders.contentEncodingHeader]?.toLowerCase() ?? '';
    if (contentEncoding == 'gzip') {
      final decodedBytes = gzip.decode(rawBody);
      if (decodedBytes.length > maxBytes) {
        throw const SubscriptionFetchException(
          SubscriptionFetchErrorCode.responseTooLarge,
        );
      }
      rawBody = Uint8List.fromList(decodedBytes);
    }

    final usage = parseUserInfoHeader(headers[userInfoHeader]);
    return _HopResponse.complete(
      SubscriptionFetchResult(
        body: utf8.decode(rawBody, allowMalformed: true),
        usage: usage,
      ),
    );
  }

  Future<Uint8List> _readFixedLengthBody(
    Uint8List initialBody,
    StreamIterator<Uint8List> iterator,
    int contentLength,
  ) async {
    final buffer = BytesBuilder(copy: false);
    if (initialBody.isNotEmpty) {
      final take = initialBody.length > contentLength
          ? contentLength
          : initialBody.length;
      buffer.add(Uint8List.sublistView(initialBody, 0, take));
    }
    while (buffer.length < contentLength && await iterator.moveNext()) {
      final chunk = iterator.current;
      final remaining = contentLength - buffer.length;
      final take = chunk.length > remaining ? remaining : chunk.length;
      buffer.add(Uint8List.sublistView(chunk, 0, take));
    }
    if (buffer.length < contentLength) {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.fetchFailed,
        stage: SubscriptionFetchStage.tcp,
      );
    }
    return buffer.takeBytes();
  }

  Future<Uint8List> _readBodyUntilEof(
    Uint8List initialBody,
    StreamIterator<Uint8List> iterator,
  ) async {
    final buffer = BytesBuilder(copy: false);
    if (initialBody.length > maxBytes) {
      throw const SubscriptionFetchException(
        SubscriptionFetchErrorCode.responseTooLarge,
      );
    }
    if (initialBody.isNotEmpty) {
      buffer.add(initialBody);
    }
    while (await iterator.moveNext()) {
      final chunk = iterator.current;
      if (buffer.length + chunk.length > maxBytes) {
        throw const SubscriptionFetchException(
          SubscriptionFetchErrorCode.responseTooLarge,
        );
      }
      buffer.add(chunk);
    }
    return buffer.takeBytes();
  }

  Future<Uint8List> _readChunkedBody(
    Uint8List initialBody,
    StreamIterator<Uint8List> iterator,
  ) async {
    final pending = BytesBuilder(copy: false);
    if (initialBody.isNotEmpty) {
      pending.add(initialBody);
    }
    final decoded = BytesBuilder(copy: false);

    while (true) {
      final data = pending.toBytes();
      final lineEnd = _indexOfCrlf(data);
      if (lineEnd == -1) {
        if (data.length > _maxHeaderBytes) {
          throw const SubscriptionFetchException(
            SubscriptionFetchErrorCode.fetchFailed,
            stage: SubscriptionFetchStage.http,
          );
        }
        if (!await iterator.moveNext()) {
          throw const SubscriptionFetchException(
            SubscriptionFetchErrorCode.fetchFailed,
            stage: SubscriptionFetchStage.tcp,
          );
        }
        pending.add(iterator.current);
        continue;
      }

      final sizeLine = latin1.decode(Uint8List.sublistView(data, 0, lineEnd));
      final hexPart = sizeLine.split(';').first.trim();
      final chunkSize = int.tryParse(hexPart, radix: 16);
      if (chunkSize == null || chunkSize < 0) {
        throw const SubscriptionFetchException(
          SubscriptionFetchErrorCode.fetchFailed,
          stage: SubscriptionFetchStage.http,
        );
      }
      if (decoded.length + chunkSize > maxBytes) {
        throw const SubscriptionFetchException(
          SubscriptionFetchErrorCode.responseTooLarge,
        );
      }

      if (chunkSize == 0) {
        return decoded.takeBytes();
      }

      final neededLength = lineEnd + 2 + chunkSize + 2;
      if (data.length < neededLength) {
        if (!await iterator.moveNext()) {
          throw const SubscriptionFetchException(
            SubscriptionFetchErrorCode.fetchFailed,
            stage: SubscriptionFetchStage.tcp,
          );
        }
        pending.add(iterator.current);
        continue;
      }

      decoded.add(
        Uint8List.sublistView(data, lineEnd + 2, lineEnd + 2 + chunkSize),
      );
      final remainder = Uint8List.sublistView(data, neededLength);
      pending.clear();
      if (remainder.isNotEmpty) {
        pending.add(remainder);
      }
    }
  }

  static int _indexOfHeaderTerminator(Uint8List bytes) {
    for (var i = 0; i <= bytes.length - 4; i++) {
      if (bytes[i] == 13 &&
          bytes[i + 1] == 10 &&
          bytes[i + 2] == 13 &&
          bytes[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }

  static int _indexOfCrlf(Uint8List bytes) {
    for (var i = 0; i <= bytes.length - 2; i++) {
      if (bytes[i] == 13 && bytes[i + 1] == 10) {
        return i;
      }
    }
    return -1;
  }

  static String _formatRequestTarget(Uri uri) {
    final path = uri.path.isEmpty ? '/' : uri.path;
    return uri.hasQuery ? '$path?${uri.query}' : path;
  }

  static String _sanitizeHeaderValue(String value) {
    return value.replaceAll('\r', '').replaceAll('\n', '').trim();
  }

  Future<List<InternetAddress>> _resolveHostViaDoh(String host) async {
    final customResolver = _dohResolver;
    if (customResolver != null) {
      try {
        final results = await customResolver(host)
            .timeout(_effectiveDohTimeout);
        return results.where(_isSafeResolvedAddress).toList(growable: false);
      } catch (_) {
        return const <InternetAddress>[];
      }
    }

    for (final endpoint in _dohEndpoints) {
      final ipv4 = await _queryDohEndpoint(endpoint, host, 'A');
      if (ipv4.isNotEmpty) {
        return ipv4;
      }
      final ipv6 = await _queryDohEndpoint(endpoint, host, 'AAAA');
      if (ipv6.isNotEmpty) {
        return ipv6;
      }
    }
    return const <InternetAddress>[];
  }

  Duration get _effectiveDohTimeout =>
      timeout < _dohTimeout ? timeout : _dohTimeout;

  Future<List<InternetAddress>> _queryDohEndpoint(
    Uri baseEndpoint,
    String host,
    String recordType,
  ) async {
    final queryUri = baseEndpoint.replace(
      queryParameters: <String, String>{'name': host, 'type': recordType},
    );
    final dohTimeout = _effectiveDohTimeout;
    final client = HttpClient();
    client.connectionTimeout = dohTimeout;

    try {
      final request = await client.getUrl(queryUri).timeout(dohTimeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');

      final response = await request.close().timeout(dohTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.listen((_) {}).cancel();
        return const <InternetAddress>[];
      }
      if (response.contentLength > _dohMaxBytes) {
        await response.listen((_) {}).cancel();
        return const <InternetAddress>[];
      }

      final buffer = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(dohTimeout)) {
        if (buffer.length + chunk.length > _dohMaxBytes) {
          return const <InternetAddress>[];
        }
        buffer.add(chunk);
      }

      return _parseDohJsonAddresses(
        utf8.decode(buffer.takeBytes(), allowMalformed: true),
        expectedType: recordType == 'AAAA' ? 28 : 1,
      );
    } catch (_) {
      return const <InternetAddress>[];
    } finally {
      client.close(force: true);
    }
  }

  static List<InternetAddress> _parseDohJsonAddresses(
    String rawBody, {
    required int expectedType,
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawBody);
    } catch (_) {
      return const <InternetAddress>[];
    }

    if (decoded is! Map<String, dynamic>) {
      return const <InternetAddress>[];
    }
    if (decoded['Status'] != 0) {
      return const <InternetAddress>[];
    }

    final answers = decoded['Answer'];
    if (answers is! List) {
      return const <InternetAddress>[];
    }

    final addresses = <InternetAddress>[];
    final seen = <String>{};
    for (final entry in answers) {
      if (entry is! Map) continue;
      if (entry['type'] != expectedType) continue;
      final data = entry['data'];
      if (data is! String) continue;
      final parsed = InternetAddress.tryParse(data.trim());
      if (parsed == null || !_isSafeResolvedAddress(parsed)) continue;
      if (seen.add(parsed.address)) {
        addresses.add(parsed);
      }
    }
    return addresses;
  }

  /// Returns `true` only for globally routable public IPv4/IPv6 unicast
  /// addresses; fails closed on loopback, private, CGNAT, link-local,
  /// site-local, ULA, IPv4-mapped/NAT64, documentation, benchmarking,
  /// multicast, broadcast, and reserved ranges.
  static bool _isSafeResolvedAddress(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
      return false;
    }
    if (address == InternetAddress.anyIPv4 ||
        address == InternetAddress.anyIPv6) {
      return false;
    }

    final bytes = address.rawAddress;
    if (address.type == InternetAddressType.IPv4 && bytes.length == 4) {
      return _isSafePublicIpv4(bytes);
    }
    if (address.type == InternetAddressType.IPv6 && bytes.length == 16) {
      return _isSafePublicIpv6(bytes);
    }
    return false;
  }

  static bool _isSafePublicIpv4(Uint8List bytes) {
    final b0 = bytes[0];
    final b1 = bytes[1];
    final b2 = bytes[2];

    if (b0 == 0) return false; // 0.0.0.0/8 ("This" network)
    if (b0 == 10) return false; // 10.0.0.0/8 (RFC 1918 private)
    if (b0 == 100 && b1 >= 64 && b1 <= 127) {
      return false; // 100.64.0.0/10 (RFC 6598 CGNAT)
    }
    if (b0 == 127) return false; // 127.0.0.0/8 (Loopback)
    if (b0 == 169 && b1 == 254) return false; // 169.254.0.0/16 (Link-local)
    if (b0 == 172 && b1 >= 16 && b1 <= 31) {
      return false; // 172.16.0.0/12 (RFC 1918 private)
    }
    if (b0 == 192 && b1 == 0 && b2 == 0) {
      return false; // 192.0.0.0/24 (IETF protocol assignments)
    }
    if (b0 == 192 && b1 == 0 && b2 == 2) {
      return false; // 192.0.2.0/24 (TEST-NET-1)
    }
    if (b0 == 192 && b1 == 88 && b2 == 99) {
      return false; // 192.88.99.0/24 (6to4 relay anycast)
    }
    if (b0 == 192 && b1 == 168) {
      return false; // 192.168.0.0/16 (RFC 1918 private)
    }
    if (b0 == 198 && (b1 == 18 || b1 == 19)) {
      return false; // 198.18.0.0/15 (Benchmarking)
    }
    if (b0 == 198 && b1 == 51 && b2 == 100) {
      return false; // 198.51.100.0/24 (TEST-NET-2)
    }
    if (b0 == 203 && b1 == 0 && b2 == 113) {
      return false; // 203.0.113.0/24 (TEST-NET-3)
    }
    if (b0 >= 224) {
      return false; // 224.0.0.0/4 multicast, 240.0.0.0/4 reserved, broadcast
    }
    return true;
  }

  static bool _isSafePublicIpv6(Uint8List bytes) {
    final b0 = bytes[0];
    final b1 = bytes[1];
    final b2 = bytes[2];
    final b3 = bytes[3];

    // Only 2000::/3 is Global Unicast IPv6. Rejecting everything outside it
    // blocks ::/128, ::1/128, IPv4-mapped (::ffff:0:0/96), NAT64 (64:ff9b::/96),
    // Discard-Only (100::/64), ULA private (fc00::/7), link-local (fe80::/10),
    // site-local (fec0::/10), and multicast (ff00::/8).
    if ((b0 & 0xE0) != 0x20) return false;

    // 2001::/23 (IETF protocol assignments: Teredo, Benchmarking, ORCHID, etc.)
    if (b0 == 0x20 && b1 == 0x01 && (b2 & 0xFE) == 0x00) return false;

    // 2001:db8::/32 (Documentation)
    if (b0 == 0x20 && b1 == 0x01 && b2 == 0x0D && b3 == 0xB8) return false;

    // 2002::/16 (6to4 — deprecated, can embed private IPv4)
    if (b0 == 0x20 && b1 == 0x02) return false;

    // 3fff::/20 (Documentation, RFC 9637)
    if (b0 == 0x3F && b1 == 0xFF && (b2 & 0xF0) == 0x00) return false;

    return true;
  }

  Future<SubscriptionFetchStage> _classifyTransportFailure(Uri uri) async {
    final host = _normalizeHost(uri.host);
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

  static String _normalizeHost(String rawHost) {
    var host = rawHost.trim();
    if (host.startsWith('[') && host.endsWith(']') && host.length >= 2) {
      host = host.substring(1, host.length - 1);
    }
    return host;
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
