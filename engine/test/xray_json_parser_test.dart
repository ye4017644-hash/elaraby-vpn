import 'dart:convert';

import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser.dart';
import 'package:test/test.dart';

void main() {
  final fixedClock = () => DateTime.utc(2026, 12, 28, 10, 0, 0);

  XrayJsonParser buildJsonParser() {
    var seq = 0;
    return XrayJsonParser(
      idGenerator: () => 'id_${++seq}',
      clock: fixedClock,
    );
  }

  SubscriptionParser buildSubParser() {
    var seq = 0;
    return SubscriptionParser(
      idGenerator: () => 'sub_id_${++seq}',
      clock: fixedClock,
    );
  }

  Map<String, dynamic> vlessRealityConfig({
    String remarks = 'NL-Reality',
    String address = 'vless.example.com',
    int port = 443,
  }) {
    return <String, dynamic>{
      'remarks': remarks,
      'outbounds': <Map<String, dynamic>>[
        <String, dynamic>{
          'tag': 'proxy',
          'protocol': 'vless',
          'settings': <String, dynamic>{
            'vnext': <Map<String, dynamic>>[
              <String, dynamic>{
                'address': address,
                'port': port,
                'users': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': '11111111-2222-3333-4444-555555555555',
                    'encryption': 'none',
                    'flow': 'xtls-rprx-vision',
                  },
                ],
              },
            ],
          },
          'streamSettings': <String, dynamic>{
            'network': 'tcp',
            'security': 'reality',
            'realitySettings': <String, dynamic>{
              'serverName': 'cdn.example.com',
              'fingerprint': 'chrome',
              'publicKey': 'test-public-key-123',
              'shortId': '01020304',
              'spiderX': '/',
            },
          },
        },
        <String, dynamic>{'tag': 'direct', 'protocol': 'freedom'},
        <String, dynamic>{'tag': 'block', 'protocol': 'blackhole'},
        <String, dynamic>{'tag': 'dns-out', 'protocol': 'dns'},
        <String, dynamic>{'tag': 'loop', 'protocol': 'loopback'},
      ],
    };
  }

  group('XrayJsonParser - Valid Configurations', () {
    test(
      'parses single VLESS Reality config and silently ignores internal outbounds',
      () {
        final parser = buildJsonParser();
        final result = parser.parse(
          jsonEncode(vlessRealityConfig()),
          source: ProfileSource.manual,
        );

        expect(result.errors, isEmpty);
        expect(result.skippedDuplicates, 0);
        expect(result.profiles, hasLength(1));

        final p = result.profiles.single;
        expect(p.id, 'id_1');
        expect(p.name, 'NL-Reality');
        expect(p.protocol, VpnProtocol.vless);
        expect(p.source, ProfileSource.manual);
        expect(p.server, 'vless.example.com');
        expect(p.port, 443);
        expect(p.uuid, '11111111-2222-3333-4444-555555555555');
        expect(p.flow, 'xtls-rprx-vision');
        expect(p.transport, TransportType.tcp);
        expect(p.security, SecurityType.reality);
        expect(p.sni, 'cdn.example.com');
        expect(p.fingerprint, 'chrome');
        expect(p.publicKey, 'test-public-key-123');
        expect(p.shortId, '01020304');
        expect(p.spiderX, '/');
      },
    );

    test(
      'parses array of all 5 supported protocols and deduplicates equivalent nodes',
      () {
        final payload = <Map<String, dynamic>>[
          vlessRealityConfig(remarks: 'Node-VLESS'),
          // Duplicate of Node-VLESS with different remarks only -> must be deduplicated.
          vlessRealityConfig(remarks: 'Node-VLESS-Copy'),
          <String, dynamic>{
            'remarks': 'Node-VMess',
            'outbounds': <Map<String, dynamic>>[
              <String, dynamic>{
                'protocol': 'vmess',
                'settings': <String, dynamic>{
                  'vnext': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'address': 'vmess.example.com',
                      'port': 8443,
                      'users': <Map<String, dynamic>>[
                        <String, dynamic>{
                          'id': '22222222-3333-4444-5555-666666666666',
                          'alterId': 0,
                          'security': 'aes-128-gcm',
                        },
                      ],
                    },
                  ],
                },
                'streamSettings': <String, dynamic>{
                  'network': 'ws',
                  'security': 'tls',
                  'wsSettings': <String, dynamic>{
                    'path': '/ws-path',
                    'headers': <String, dynamic>{'Host': 'ws.example.com'},
                  },
                  'tlsSettings': <String, dynamic>{
                    'serverName': 'ws.example.com',
                    'alpn': <String>['http/1.1'],
                    'fingerprint': 'firefox',
                  },
                },
              },
            ],
          },
          <String, dynamic>{
            'remarks': 'Node-Trojan',
            'outbounds': <Map<String, dynamic>>[
              <String, dynamic>{
                'protocol': 'trojan',
                'settings': <String, dynamic>{
                  'servers': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'address': 'trojan.example.com',
                      'port': 443,
                      'password': 'trojan-secret-password',
                    },
                  ],
                },
                'streamSettings': <String, dynamic>{
                  'network': 'grpc',
                  'security': 'tls',
                  'grpcSettings': <String, dynamic>{
                    'serviceName': 'grpc-svc',
                  },
                  'tlsSettings': <String, dynamic>{
                    'serverName': 'trojan.example.com',
                    'alpn': <String>['h2'],
                  },
                },
              },
            ],
          },
          <String, dynamic>{
            'remarks': 'Node-SS',
            'outbounds': <Map<String, dynamic>>[
              <String, dynamic>{
                'protocol': 'shadowsocks',
                'settings': <String, dynamic>{
                  'servers': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'address': 'ss.example.com',
                      'port': 1080,
                      'method': 'chacha20-ietf-poly1305',
                      'password': 'ss-secret-password',
                    },
                  ],
                },
              },
            ],
          },
          <String, dynamic>{
            'remarks': 'Node-HY2',
            'outbounds': <Map<String, dynamic>>[
              <String, dynamic>{
                'protocol': 'hysteria',
                'settings': <String, dynamic>{
                  'version': 2,
                  'address': 'hy2.example.com',
                  'port': 443,
                },
                'streamSettings': <String, dynamic>{
                  'network': 'hysteria',
                  'hysteriaSettings': <String, dynamic>{
                    'version': 2,
                    'auth': 'hy2-secret-auth',
                  },
                  'finalmask': <String, dynamic>{
                    'udp': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'type': 'salamander',
                        'settings': <String, dynamic>{
                          'password': 'salamander-pass',
                        },
                      },
                    ],
                  },
                  'security': 'tls',
                  'tlsSettings': <String, dynamic>{
                    'serverName': 'hy2.example.com',
                    'alpn': <String>['h3'],
                    'allowInsecure': true,
                  },
                },
              },
            ],
          },
        ];

        final parser = buildJsonParser();
        final result = parser.parse(
          jsonEncode(payload),
          subscriptionId: 'sub_1',
        );

        expect(result.errors, isEmpty);
        expect(result.skippedDuplicates, 1);
        expect(result.profiles, hasLength(5));

        final byProto = <VpnProtocol, Profile>{
          for (final p in result.profiles) p.protocol: p,
        };

        final vmess = byProto[VpnProtocol.vmess]!;
        expect(vmess.transport, TransportType.ws);
        expect(vmess.transportPath, '/ws-path');
        expect(vmess.transportHost, 'ws.example.com');
        expect(vmess.security, SecurityType.tls);
        expect(vmess.alpn, <String>['http/1.1']);

        final trojan = byProto[VpnProtocol.trojan]!;
        expect(trojan.transport, TransportType.grpc);
        expect(trojan.grpcServiceName, 'grpc-svc');
        expect(trojan.password, 'trojan-secret-password');

        final ss = byProto[VpnProtocol.shadowsocks]!;
        expect(ss.method, 'chacha20-ietf-poly1305');
        expect(ss.password, 'ss-secret-password');
        expect(ss.security, SecurityType.none);

        final hy2 = byProto[VpnProtocol.hysteria2]!;
        expect(hy2.password, 'hy2-secret-auth');
        expect(hy2.obfsType, 'salamander');
        expect(hy2.obfsPassword, 'salamander-pass');
        expect(hy2.security, SecurityType.tls);
        expect(hy2.allowInsecure, isTrue);
        expect(hy2.subscriptionId, 'sub_1');
      },
    );

    test('parses standalone outbound object directly', () {
      final standalone = <String, dynamic>{
        'tag': 'Direct-Trojan',
        'protocol': 'trojan',
        'settings': <String, dynamic>{
          'servers': <Map<String, dynamic>>[
            <String, dynamic>{
              'address': 'solo.example.com',
              'port': 443,
              'password': 'solo-password',
            },
          ],
        },
        'streamSettings': <String, dynamic>{
          'network': 'raw',
          'security': 'tls',
          'tlsSettings': <String, dynamic>{
            'serverName': 'solo.example.com',
          },
        },
      };

      final parser = buildJsonParser();
      final result = parser.parse(
        jsonEncode(standalone),
        source: ProfileSource.manual,
      );

      expect(result.errors, isEmpty);
      expect(result.profiles, hasLength(1));
      expect(result.profiles.single.name, 'Direct-Trojan');
      expect(result.profiles.single.transport, TransportType.tcp);
      expect(result.profiles.single.security, SecurityType.tls);
    });
  });

  group('XrayJsonParser - Honest Rejection & Zero Leakage', () {
    test(
      'rejects unsupported protocols, transports, and features without leaking secrets',
      () {
        final payload = <Map<String, dynamic>>[
          // 1. Unsupported protocol (wireguard)
          <String, dynamic>{
            'remarks': 'WG-Secret-Node',
            'outbounds': <Map<String, dynamic>>[
              <String, dynamic>{
                'protocol': 'wireguard',
                'settings': <String, dynamic>{
                  'secretKey': 'SUPER-SECRET-WG-KEY',
                },
              },
            ],
          },
          // 2. Unsupported transport (xhttp)
          <String, dynamic>{
            'remarks': 'VLESS-XHTTP',
            'outbounds': <Map<String, dynamic>>[
              <String, dynamic>{
                'protocol': 'vless',
                'settings': <String, dynamic>{
                  'vnext': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'address': 'xhttp.example.com',
                      'port': 443,
                      'users': <Map<String, dynamic>>[
                        <String, dynamic>{
                          'id': '11111111-2222-3333-4444-555555555555',
                          'encryption': 'none',
                        },
                      ],
                    },
                  ],
                },
                'streamSettings': <String, dynamic>{
                  'network': 'xhttp',
                  'security': 'tls',
                },
              },
            ],
          },
          // 3. Unsupported mux enabled
          <String, dynamic>{
            'outbounds': <Map<String, dynamic>>[
              <String, dynamic>{
                'protocol': 'trojan',
                'mux': <String, dynamic>{'enabled': true, 'concurrency': 8},
                'settings': <String, dynamic>{
                  'servers': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'address': 'mux.example.com',
                      'port': 443,
                      'password': 'mux-secret-password',
                    },
                  ],
                },
              },
            ],
          },
          // 4. Unsupported dialerProxy chaining
          <String, dynamic>{
            'outbounds': <Map<String, dynamic>>[
              <String, dynamic>{
                'protocol': 'trojan',
                'settings': <String, dynamic>{
                  'servers': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'address': 'chain.example.com',
                      'port': 443,
                      'password': 'chain-secret-password',
                    },
                  ],
                },
                'streamSettings': <String, dynamic>{
                  'network': 'tcp',
                  'sockopt': <String, dynamic>{'dialerProxy': 'hop-1'},
                },
              },
            ],
          },
          // 5. Unsupported certificate pinning
          <String, dynamic>{
            'outbounds': <Map<String, dynamic>>[
              <String, dynamic>{
                'protocol': 'trojan',
                'settings': <String, dynamic>{
                  'servers': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'address': 'pin.example.com',
                      'port': 443,
                      'password': 'pin-secret-password',
                    },
                  ],
                },
                'streamSettings': <String, dynamic>{
                  'network': 'tcp',
                  'security': 'tls',
                  'tlsSettings': <String, dynamic>{
                    'serverName': 'pin.example.com',
                    'pinnedPeerCertificateChainSha256': <String>['abc123'],
                  },
                },
              },
            ],
          },
          // 6. Unsupported Hysteria2 udphop
          <String, dynamic>{
            'outbounds': <Map<String, dynamic>>[
              <String, dynamic>{
                'protocol': 'hysteria',
                'settings': <String, dynamic>{
                  'version': 2,
                  'address': 'hop.example.com',
                  'port': 443,
                },
                'streamSettings': <String, dynamic>{
                  'network': 'hysteria',
                  'hysteriaSettings': <String, dynamic>{
                    'version': 2,
                    'auth': 'hop-secret',
                    'udphop': <String, dynamic>{'port': '20000-30000'},
                  },
                  'security': 'tls',
                },
              },
            ],
          },
        ];

        final parser = buildJsonParser();
        final result = parser.parse(jsonEncode(payload));

        expect(result.profiles, isEmpty);
        expect(result.errors, hasLength(6));
        expect(
          result.errors.map((e) => e.code).toList(),
          <EngineErrorCode>[
            EngineErrorCode.unsupportedProtocol,
            EngineErrorCode.unsupportedTransport,
            EngineErrorCode.unsupportedFeature,
            EngineErrorCode.unsupportedFeature,
            EngineErrorCode.unsupportedFeature,
            EngineErrorCode.unsupportedFeature,
          ],
        );

        final serializedErrors =
            '${result.toString()} ${result.errors.map((e) => e.toString()).join(" ")}';
        expect(serializedErrors, isNot(contains('SUPER-SECRET-WG-KEY')));
        expect(serializedErrors, isNot(contains('mux-secret-password')));
        expect(serializedErrors, isNot(contains('xhttp.example.com')));
      },
    );

    test(
        'throws invalidJson on malformed JSON and emptySubscription on internal-only outbounds',
        () {
      final parser = buildJsonParser();

      expect(
        () => parser.parse('{not-valid-json'),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.invalidJson,
          ),
        ),
      );

      final onlyInternal = jsonEncode(<String, dynamic>{
        'outbounds': <Map<String, dynamic>>[
          <String, dynamic>{'protocol': 'freedom', 'tag': 'direct'},
          <String, dynamic>{'protocol': 'blackhole', 'tag': 'block'},
        ],
      });

      expect(
        () => parser.parse(onlyInternal),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.emptySubscription,
          ),
        ),
      );
    });
  });

  group('SubscriptionParser - Xray JSON & URI Integration', () {
    test('detects raw Xray JSON and Base64-encoded Xray JSON payloads', () {
      final subParser = buildSubParser();
      final jsonText = jsonEncode(<Map<String, dynamic>>[
        vlessRealityConfig(remarks: 'JSON-Node-1', address: 'j1.example.com'),
        vlessRealityConfig(remarks: 'JSON-Node-2', address: 'j2.example.com'),
      ]);

      final rawResult = subParser.parse(jsonText, subscriptionId: 'sub_json');
      expect(rawResult.errors, isEmpty);
      expect(rawResult.profiles, hasLength(2));
      expect(rawResult.profiles.first.subscriptionId, 'sub_json');
      expect(rawResult.profiles.first.source, ProfileSource.subscription);

      final b64Payload = base64Encode(utf8.encode(jsonText));
      final b64Result = subParser.parse(b64Payload, subscriptionId: 'sub_b64');
      expect(b64Result.errors, isEmpty);
      expect(b64Result.profiles, hasLength(2));
      expect(b64Result.profiles.last.server, 'j2.example.com');
    });

    test('preserves standard URI subscription parsing unchanged', () {
      final subParser = buildSubParser();
      const vlessUri =
          'vless://11111111-2222-3333-4444-555555555555@uri.example.com:443'
          '?security=reality&encryption=none&pbk=pbk123&fp=chrome&spx=%2F'
          '&type=tcp&flow=xtls-rprx-vision&sni=uri.example.com&sid=0102#URI-Node';

      final result = subParser.parse(
        base64Encode(utf8.encode('$vlessUri\n')),
        subscriptionId: 'sub_uri',
      );

      expect(result.errors, isEmpty);
      expect(result.profiles, hasLength(1));
      expect(result.profiles.single.name, 'URI-Node');
      expect(result.profiles.single.server, 'uri.example.com');
    });
  });
}
