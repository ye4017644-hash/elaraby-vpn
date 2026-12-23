import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:elaraby_app/core/subscription_fetcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SubscriptionFetcher URL validation', () {
    test('accepts valid HTTPS URLs and trims surrounding whitespace', () {
      expect(
        SubscriptionFetcher.isValidHttpsUrl(
          '  https://sub.example.com/api/v1/sub?token=abc  ',
        ),
        isTrue,
      );
      expect(
        SubscriptionFetcher.isValidHttpsUrl('https://sub.example.com:8443/sub'),
        isTrue,
      );

      final uri = SubscriptionFetcher.validateUrl(
        '  https://sub.example.com/sub  ',
      );
      expect(uri.scheme, 'https');
      expect(uri.host, 'sub.example.com');
      expect(uri.path, '/sub');
    });

    test(
      'rejects non-HTTPS, empty, or malformed URLs without leaking input',
      () {
        for (final badUrl in const <String>[
          '',
          '   ',
          'http://sub.example.com/secret-token',
          'ftp://sub.example.com/sub',
          'vless://uuid@example.com:443',
          'https:///missing-host',
          'https://sub.example.com:70000/sub',
        ]) {
          expect(SubscriptionFetcher.isValidHttpsUrl(badUrl), isFalse);
          expect(
            () => SubscriptionFetcher.validateUrl(badUrl),
            throwsA(
              isA<SubscriptionFetchException>()
                  .having(
                    (e) => e.code,
                    'code',
                    SubscriptionFetchErrorCode.invalidUrl,
                  )
                  .having((e) => e.statusCode, 'statusCode', isNull)
                  .having(
                    (e) => e.toString(),
                    'toString',
                    isNot(contains('secret-token')),
                  ),
            ),
          );
        }
      },
    );
  });

  group('SubscriptionFetcher HTTP behavior', () {
    test('downloads UTF-8 payload over HTTPS, sends standard headers, disables auto-redirects, and closes client', () async {
      late _FakeHttpClient client;
      final requestedUris = <Uri>[];
      final requests = <_FakeHttpClientRequest>[];

      final fetcher = SubscriptionFetcher(
        httpClientFactory: () {
          client = _FakeHttpClient((Uri uri) async {
            requestedUris.add(uri);
            final req = _FakeHttpClientRequest(
              onClose: () async => _FakeHttpClientResponse.text(
                statusCode: HttpStatus.ok,
                body: 'vless://11111111-2222-3333-4444-555555555555@example.com:443#Node1\n',
              ),
            );
            requests.add(req);
            return req;
          });
          return client;
        },
      );

      final body = await fetcher.fetch('https://sub.example.com/list');

      expect(body, contains('vless://'));
      expect(requestedUris, <Uri>[Uri.parse('https://sub.example.com/list')]);
      expect(requests.single.followRedirects, isFalse);
      expect(
        requests.single.headers.value(HttpHeaders.userAgentHeader),
        'v2rayN/7.25.6',
      );
      expect(
        requests.single.headers.value(HttpHeaders.acceptHeader),
        'text/plain, */*',
      );
      expect(requests.single.headers.value('x-hwid'), isNull);
      expect(client.closed, isTrue);
      expect(client.closedForce, isTrue);
    });

    test('allows overriding User-Agent via constructor for tests', () async {
      final requests = <_FakeHttpClientRequest>[];

      final fetcher = SubscriptionFetcher(
        userAgent: 'CustomTestAgent/1.0',
        httpClientFactory: () => _FakeHttpClient((Uri uri) async {
          final req = _FakeHttpClientRequest(
            onClose: () async => _FakeHttpClientResponse.text(
              statusCode: HttpStatus.ok,
              body: 'ok',
            ),
          );
          requests.add(req);
          return req;
        }),
      );

      final body = await fetcher.fetch('https://sub.example.com/list');

      expect(body, 'ok');
      expect(
        requests.single.headers.value(HttpHeaders.userAgentHeader),
        'CustomTestAgent/1.0',
      );
      expect(
        requests.single.headers.value(HttpHeaders.acceptHeader),
        SubscriptionFetcher.defaultAcceptHeader,
      );
    });

    test('follows valid HTTPS redirects (absolute and relative) and sends headers on every hop', () async {
      final visited = <String>[];
      final requests = <_FakeHttpClientRequest>[];

      final fetcher = SubscriptionFetcher(
        httpClientFactory: () => _FakeHttpClient((Uri uri) async {
          visited.add(uri.toString());
          late _FakeHttpClientRequest req;
          if (uri.path == '/start') {
            req = _FakeHttpClientRequest(
              onClose: () async => _FakeHttpClientResponse.empty(
                statusCode: HttpStatus.found,
                headers: const <String, String>{
                  HttpHeaders.locationHeader: '/step2',
                },
              ),
            );
          } else if (uri.path == '/step2') {
            req = _FakeHttpClientRequest(
              onClose: () async => _FakeHttpClientResponse.empty(
                statusCode: HttpStatus.movedPermanently,
                headers: const <String, String>{
                  HttpHeaders.locationHeader: 'https://cdn.example.com/final',
                },
              ),
            );
          } else {
            req = _FakeHttpClientRequest(
              onClose: () async => _FakeHttpClientResponse.text(
                statusCode: HttpStatus.ok,
                body: 'subscription-payload',
              ),
            );
          }
          requests.add(req);
          return req;
        }),
      );

      final body = await fetcher.fetch('https://sub.example.com/start');

      expect(body, 'subscription-payload');
      expect(visited, <String>[
        'https://sub.example.com/start',
        'https://sub.example.com/step2',
        'https://cdn.example.com/final',
      ]);
      expect(requests, hasLength(3));
      for (final req in requests) {
        expect(req.followRedirects, isFalse);
        expect(
          req.headers.value(HttpHeaders.userAgentHeader),
          SubscriptionFetcher.defaultUserAgent,
        );
        expect(
          req.headers.value(HttpHeaders.acceptHeader),
          SubscriptionFetcher.defaultAcceptHeader,
        );
        expect(req.headers.value('x-hwid'), isNull);
      }
    });

    test('blocks HTTPS-to-HTTP redirect downgrade with invalidUrl', () async {
      final fetcher = SubscriptionFetcher(
        httpClientFactory: () => _FakeHttpClient((Uri uri) async {
          return _FakeHttpClientRequest(
            onClose: () async => _FakeHttpClientResponse.empty(
              statusCode: HttpStatus.found,
              headers: const <String, String>{
                HttpHeaders.locationHeader:
                    'http://insecure.example.com/secret',
              },
            ),
          );
        }),
      );

      await expectLater(
        () => fetcher.fetch('https://sub.example.com/start'),
        throwsA(
          isA<SubscriptionFetchException>()
              .having(
                (e) => e.code,
                'code',
                SubscriptionFetchErrorCode.invalidUrl,
              )
              .having((e) => e.statusCode, 'statusCode', isNull)
              .having(
                (e) => e.toString(),
                'toString',
                isNot(contains('insecure.example.com')),
              ),
        ),
      );
    });

    test('rejects redirect chains exceeding maxRedirects with fetchFailed and null statusCode', () async {
      var hops = 0;
      final fetcher = SubscriptionFetcher(
        maxRedirects: 2,
        httpClientFactory: () => _FakeHttpClient((Uri uri) async {
          hops++;
          return _FakeHttpClientRequest(
            onClose: () async => _FakeHttpClientResponse.empty(
              statusCode: HttpStatus.temporaryRedirect,
              headers: <String, String>{
                HttpHeaders.locationHeader: 'https://sub.example.com/hop/$hops',
              },
            ),
          );
        }),
      );

      await expectLater(
        () => fetcher.fetch('https://sub.example.com/hop/0'),
        throwsA(
          isA<SubscriptionFetchException>()
              .having(
                (e) => e.code,
                'code',
                SubscriptionFetchErrorCode.fetchFailed,
              )
              .having((e) => e.statusCode, 'statusCode', isNull),
        ),
      );
      expect(hops, 3);
    });

    test('rejects non-2xx HTTP responses with fetchFailed and preserves statusCode without leakage', () async {
      for (final status in const <int>[
        HttpStatus.unauthorized,
        HttpStatus.notFound,
        HttpStatus.internalServerError,
      ]) {
        final fetcher = SubscriptionFetcher(
          httpClientFactory: () => _FakeHttpClient((Uri uri) async {
            return _FakeHttpClientRequest(
              onClose: () async => _FakeHttpClientResponse.text(
                statusCode: status,
                body: 'secret-error-body',
              ),
            );
          }),
        );

        await expectLater(
          () => fetcher.fetch('https://sub.example.com/secret-path'),
          throwsA(
            isA<SubscriptionFetchException>()
                .having(
                  (e) => e.code,
                  'code',
                  SubscriptionFetchErrorCode.fetchFailed,
                )
                .having((e) => e.statusCode, 'statusCode', status)
                .having(
                  (e) => e.toString(),
                  'toString',
                  'SubscriptionFetchException(fetchFailed, $status)',
                ),
          ),
        );
      }
    });

    test(
      'rejects oversized contentLength header with responseTooLarge',
      () async {
        final fetcher = SubscriptionFetcher(
          maxBytes: 64,
          httpClientFactory: () => _FakeHttpClient((Uri uri) async {
            return _FakeHttpClientRequest(
              onClose: () async => _FakeHttpClientResponse(
                statusCode: HttpStatus.ok,
                contentLength: 1024,
                stream: const Stream<List<int>>.empty(),
              ),
            );
          }),
        );

        await expectLater(
          () => fetcher.fetch('https://sub.example.com/large'),
          throwsA(
            isA<SubscriptionFetchException>()
                .having(
                  (e) => e.code,
                  'code',
                  SubscriptionFetchErrorCode.responseTooLarge,
                )
                .having((e) => e.statusCode, 'statusCode', isNull),
          ),
        );
      },
    );

    test(
      'rejects oversized chunked stream when contentLength is unknown',
      () async {
        final fetcher = SubscriptionFetcher(
          maxBytes: 10,
          httpClientFactory: () => _FakeHttpClient((Uri uri) async {
            return _FakeHttpClientRequest(
              onClose: () async => _FakeHttpClientResponse(
                statusCode: HttpStatus.ok,
                contentLength: -1,
                stream: Stream<List<int>>.fromIterable(<List<int>>[
                  utf8.encode('123456'),
                  utf8.encode('78901'),
                ]),
              ),
            );
          }),
        );

        await expectLater(
          () => fetcher.fetch('https://sub.example.com/chunked-large'),
          throwsA(
            isA<SubscriptionFetchException>()
                .having(
                  (e) => e.code,
                  'code',
                  SubscriptionFetchErrorCode.responseTooLarge,
                )
                .having((e) => e.statusCode, 'statusCode', isNull),
          ),
        );
      },
    );

    test('enforces timeout and maps stalled stream to fetchFailed with null statusCode', () async {
      final controller = StreamController<List<int>>();
      addTearDown(controller.close);

      final fetcher = SubscriptionFetcher(
        timeout: const Duration(milliseconds: 30),
        httpClientFactory: () => _FakeHttpClient((Uri uri) async {
          return _FakeHttpClientRequest(
            onClose: () async => _FakeHttpClientResponse(
              statusCode: HttpStatus.ok,
              contentLength: -1,
              stream: controller.stream,
            ),
          );
        }),
      );

      await expectLater(
        () => fetcher.fetch('https://sub.example.com/slow'),
        throwsA(
          isA<SubscriptionFetchException>()
              .having(
                (e) => e.code,
                'code',
                SubscriptionFetchErrorCode.fetchFailed,
              )
              .having((e) => e.statusCode, 'statusCode', isNull),
        ),
      );
    });

    test('masks underlying socket errors without leaking URL or host details and keeps null statusCode', () async {
      final fetcher = SubscriptionFetcher(
        httpClientFactory: () => _FakeHttpClient((Uri uri) async {
          throw const SocketException(
            'Failed host lookup: private-secret-host.example.com',
          );
        }),
      );

      await expectLater(
        () => fetcher.fetch('https://private-secret-host.example.com/token123'),
        throwsA(
          isA<SubscriptionFetchException>()
              .having(
                (e) => e.code,
                'code',
                SubscriptionFetchErrorCode.fetchFailed,
              )
              .having((e) => e.statusCode, 'statusCode', isNull)
              .having(
                (e) => e.toString(),
                'toString',
                allOf(
                  isNot(contains('private-secret-host')),
                  isNot(contains('token123')),
                ),
              ),
        ),
      );
    });
  });
}

class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this._onGetUrl);

  final Future<HttpClientRequest> Function(Uri url) _onGetUrl;

  @override
  Duration? connectionTimeout;

  bool closed = false;
  bool closedForce = false;

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _onGetUrl(url);

  @override
  void close({bool force = false}) {
    closed = true;
    closedForce = force;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest({required this.onClose});

  final Future<HttpClientResponse> Function() onClose;

  @override
  bool followRedirects = true;

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  Future<HttpClientResponse> close() => onClose();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeHttpClientResponse({
    required this.statusCode,
    required this.contentLength,
    required Stream<List<int>> stream,
    Map<String, String> headers = const <String, String>{},
  }) : _stream = stream,
       headers = _FakeHttpHeaders(headers);

  factory _FakeHttpClientResponse.text({
    required int statusCode,
    required String body,
    Map<String, String> headers = const <String, String>{},
  }) {
    final bytes = utf8.encode(body);
    return _FakeHttpClientResponse(
      statusCode: statusCode,
      contentLength: bytes.length,
      stream: Stream<List<int>>.fromIterable(<List<int>>[bytes]),
      headers: headers,
    );
  }

  factory _FakeHttpClientResponse.empty({
    required int statusCode,
    Map<String, String> headers = const <String, String>{},
  }) {
    return _FakeHttpClientResponse(
      statusCode: statusCode,
      contentLength: 0,
      stream: const Stream<List<int>>.empty(),
      headers: headers,
    );
  }

  @override
  final int statusCode;

  @override
  final int contentLength;

  @override
  final HttpHeaders headers;

  final Stream<List<int>> _stream;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return _stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpHeaders implements HttpHeaders {
  _FakeHttpHeaders([Map<String, String> initial = const <String, String>{}]) {
    for (final entry in initial.entries) {
      _values[entry.key.toLowerCase()] = entry.value;
    }
  }

  final Map<String, String> _values = <String, String>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = value.toString();
  }

  @override
  String? value(String name) => _values[name.toLowerCase()];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
