import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/api_exceptions.dart';
import 'package:pt_mate/services/api/piggo_adapter.dart';
import 'package:pt_mate/services/api/site_adapter.dart';
import 'package:pt_mate/services/downloader/torrent_file_downloader_mixin.dart';

const testToken = '00000000000000000000000000000001';
const config = SiteConfig(
  id: 'piggo-test',
  name: 'PigGo',
  baseUrl: 'https://piggo.me/',
  siteType: SiteType.piggo,
  apiKey: testToken,
  cookie: 'old-cookie=never-reuse',
);
const torrent = {
  'id': 123,
  'name': 'Example',
  'small_descr': 'Subtitle',
  'size': 1073741824,
  'seeders': 2,
  'leechers': 1,
  'added_at': '2026-11-08 12:00:00',
  'page_url': 'https://piggo.me/detail/123',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<PigGoAdapter> adapter(
    void Function(RequestOptions, RequestInterceptorHandler) handler,
  ) async {
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: handler));
    final result = PigGoAdapter(client: dio);
    await result.init(config);
    return result;
  }

  void reply(
    RequestOptions request,
    RequestInterceptorHandler handler,
    Map<String, dynamic> data, {
    int status = 200,
    int code = 0,
  }) => handler.resolve(
    Response(
      requestOptions: request,
      statusCode: status,
      data: {'code': code, 'data': data, 'msg': 'example'},
    ),
  );

  test('search uses POST JSON, API origin and token only', () async {
    final a = await adapter((request, handler) {
      expect(request.method, 'POST');
      expect(request.uri.toString(), 'https://api.piggo.me/v1/api/torrents');
      expect(request.followRedirects, isFalse);
      expect(request.headers['Authorization'], 'Bearer $testToken');
      expect(
        request.headers.keys.map((key) => key.toLowerCase()),
        isNot(contains('cookie')),
      );
      expect(request.data, {
        'q': 'test',
        'page': 1,
        'per_page': 100,
        'section_id': 1,
        'category_id': [3, 5],
      });
      reply(request, handler, {
        'items': [torrent],
        'page': 1,
        'pages': 3,
        'per_page': 100,
        'total': 201,
      });
    });
    final r = await a.searchTorrents(
      keyword: ' test ',
      pageSize: 200,
      additionalParams: {
        'section_id': 1,
        'category_id': [3, 5],
        'cookie': 'no',
      },
    );
    expect(r.totalPages, 3);
    expect(r.items.single.sizeBytes, 1073741824);
    expect(r.items.single.detailUrl, 'https://piggo.me/detail/123');
    expect(r.items.single.downloadUrl, isNull);
    expect(r.items.single.discount, DiscountType.normal);
  });

  test(
    'resolves independent catalog ID groups and reuses the catalog',
    () async {
      var catalogCalls = 0;
      final a = await adapter((request, handler) {
        if (request.uri.path.endsWith('/catalog')) {
          catalogCalls++;
          reply(request, handler, {
            'sections': [
              {'id': 1, 'name': '电影'},
            ],
            'categories': [
              {'id': 3, 'name': '华语', 'section_id': 1},
              {'id': 5, 'name': '纪录片', 'section_id': 1},
            ],
            'taxonomies': [
              {'id': 3, 'name': '国语'},
              {'id': 10, 'name': ' 4K '},
            ],
            'tags': [
              {'id': 3, 'name': '华语'},
              {'id': 10, 'name': '官方'},
              {'id': 15, 'name': ' '},
            ],
          });
        } else {
          reply(request, handler, {
            'items': [
              {
                ...torrent,
                'name': 'Example 2160p',
                'category_ids': [3, '5', 3, 999],
                'taxonomy_ids': [3, 10],
                'tag_ids': [3, 10, 15],
              },
            ],
            'page': 1,
            'pages': 2,
          });
        }
      });
      final results = await Future.wait([
        a.searchTorrents(),
        a.searchTorrents(pageNumber: 2),
      ]);
      for (final result in results) {
        final item = result.items.single;
        expect(item.catalogLabels, ['华语', '纪录片', '国语', '官方']);
        expect(
          item.copyWith(collection: true).catalogLabels,
          item.catalogLabels,
        );
        expect(item.tags, [TagType.fourK]);
        expect(item.discount, DiscountType.normal);
      }
      expect(catalogCalls, 1);
      // A settings refresh replaces the catalog, then search reuses it.
      await a.getSearchCategories();
      expect((await a.searchTorrents()).items.single.catalogLabels, isNotEmpty);
      expect(catalogCalls, 2);
    },
  );

  test('missing catalog labels never turn search into an error', () async {
    var catalogCalls = 0;
    final a = await adapter((request, handler) {
      if (request.uri.path.endsWith('/catalog')) {
        catalogCalls++;
        reply(request, handler, {}, status: 503, code: 1);
      } else {
        reply(request, handler, {
          'items': [
            {
              ...torrent,
              'category_ids': [3],
              'taxonomy_ids': [10],
            },
          ],
        });
      }
    });
    for (var i = 0; i < 2; i++) {
      final item = (await a.searchTorrents()).items.single;
      expect(item.id, '123');
      expect(item.catalogLabels, isEmpty);
    }
    expect(catalogCalls, 1);
  });

  test('empty search remains a valid result', () async {
    final a = await adapter((request, handler) {
      expect(request.uri.path, '/v1/api/torrents');
      reply(request, handler, {'items': [], 'page': 1, 'pages': 0});
    });
    expect((await a.searchTorrents()).items, isEmpty);
  });

  test(
    'user profile reads nested stats and serializes zero-download ratio',
    () async {
      final a = await adapter((request, handler) {
        expect(request.uri.path, '/v1/api/me');
        expect(request.data, isEmpty);
        reply(request, handler, {
          'user': {
            'id': 42,
            'username': 'test-account',
            'stats': {
              'uploaded': '1.00 GB',
              'downloaded': '0 B',
              'bonus': 12.25,
            },
          },
        });
      });
      final p = await a.fetchMemberProfile();
      expect(p.uploadedBytes, 1073741824);
      expect(p.bonus, 12.25);
      expect(p.shareRate, double.infinity);
      expect(
        MemberProfile.fromJson(jsonDecode(jsonEncode(p.toJson()))).shareRate,
        double.infinity,
      );
    },
  );

  test(
    '403 notice gate is not an invalid-token error, even with code zero',
    () async {
      final a = await adapter((request, handler) {
        reply(request, handler, {'code': 'notice_unread'}, status: 403);
      });
      await expectLater(
        a.searchTorrents(),
        throwsA(
          isA<SiteServiceException>().having(
            (e) => e.message,
            'message',
            contains('必读公告'),
          ),
        ),
      );
    },
  );

  test(
    '401 is authentication failure; 429 and 422 do not echo secrets',
    () async {
      for (final code in [401, 422, 429]) {
        final a = await adapter((request, handler) {
          reply(
            request,
            handler,
            {'secret': testToken},
            status: code,
            code: code,
          );
        });
        await expectLater(
          a.searchTorrents(),
          throwsA(
            (code == 401
                    ? isA<SiteAuthenticationException>()
                    : isA<SiteServiceException>())
                .having(
                  (e) => e.toString(),
                  'error text',
                  isNot(contains(testToken)),
                ),
          ),
        );
      }
    },
  );

  test(
    'catalog and detail expose actual sections and safe page URLs',
    () async {
      final a = await adapter((request, handler) {
        if (request.uri.path.endsWith('/catalog')) {
          reply(request, handler, {
            'sections': [
              {'id': 1, 'name': '电影'},
            ],
            'categories': [
              {'id': 3, 'name': '华语', 'section_id': 1},
            ],
          });
        } else {
          reply(request, handler, {
            ...torrent,
            'page_url': 'https://elsewhere.example/foo',
          });
        }
      });
      final categories = await a.getSearchCategories();
      expect(categories.last.parseParameters(), {
        'section_id': 1,
        'category_id': [3],
      });
      final detail = await a.fetchTorrentDetail('123');
      expect(detail.webviewUrl, 'https://piggo.me/detail/123');
      expect(detail.descr, 'Subtitle');
    },
  );

  test(
    'download signs by numeric ID only and does not fetch the file',
    () async {
      var count = 0;
      final a = await adapter((request, handler) {
        count++;
        expect(request.uri.path, '/v1/api/torrents/123/download-link');
        expect(request.data, isEmpty);
        reply(request, handler, {
          'url': 'https://piggo.me/v1/web/torrents/123/dl/fake',
        });
      });
      expect(
        await a.genDlToken(id: '123', url: 'https://elsewhere.example/old'),
        'https://piggo.me/v1/web/torrents/123/dl/fake',
      );
      await expectLater(
        a.genDlToken(id: '../123'),
        throwsA(isA<SiteServiceException>()),
      );
      expect(count, 1);
    },
  );

  test('rejects download links from third-party origins', () async {
    final a = await adapter((request, handler) {
      reply(request, handler, {
        'url': 'https://example.com/v1/web/torrents/123/dl/fake',
      });
    });
    await expectLater(
      a.genDlToken(id: '123'),
      throwsA(isA<SiteServiceException>()),
    );
  });

  test('a PigGo file GET has no credentials and is not retried', () async {
    var attempts = 0;
    final client = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            attempts++;
            expect(request.method, 'GET');
            expect(
              request.headers.keys.map((key) => key.toLowerCase()),
              isNot(anyElement(isIn(['cookie', 'authorization']))),
            );
            handler.reject(
              DioException(
                requestOptions: request,
                type: DioExceptionType.receiveTimeout,
              ),
            );
          },
        ),
      );
    await expectLater(
      _FileDownloader().downloadTorrentFileCommon(
        client,
        'https://piggo.me/v1/web/torrents/123/dl/fake',
        siteConfig: config,
      ),
      throwsA(isA<Exception>()),
    );
    expect(attempts, 1);
  });

  test('missing token never falls back to old credentials', () async {
    final client = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (_, _) => fail('Must not send a request'),
        ),
      );
    final a = PigGoAdapter(client: client);
    await a.init(config.copyWith(clearApiKey: true));
    await expectLater(
      a.fetchMemberProfile(),
      throwsA(isA<SiteAuthenticationException>()),
    );
  });

  test('PigGo forces browsing on for previously saved API sites', () async {
    const disabled = SiteFeatures(
      supportTorrentBrowse: false,
      supportTorrentSearch: false,
    );
    final existing = {
      ...config.toJson(),
      'templateId': 'piggo',
      'features': disabled.toJson(),
    };
    for (final site in [
      SiteConfig.fromJson(existing),
      (await SiteConfig.fromJsonAsync(existing)).config,
      config.copyWith(features: disabled),
    ]) {
      expect(site.features.supportTorrentBrowse, isTrue);
      expect(site.features.supportTorrentSearch, isFalse);
      expect(site.toJson()['features']['supportTorrentBrowse'], isTrue);
    }
    expect(
      config.copyWith(siteType: SiteType.mteam, features: disabled)
          .features.supportTorrentBrowse,
      isFalse,
    );
  });

  test(
    'migrates saved PigGo in place without treating Cookie as the token',
    () async {
      final old = {
        ...config.toJson(),
        'siteType': 'NexusPHPWeb',
        'templateId': 'piggo',
        'baseUrl': 'https://piggo.me',
        'apiKey': null,
        'isActive': false,
        'features': const SiteFeatures(supportTorrentBrowse: false).toJson(),
      };
      final loaded = await SiteConfig.fromJsonAsync(old);
      expect(loaded.needsUpdate, isTrue);
      for (final migrated in [loaded.config, SiteConfig.fromJson(old)]) {
        expect(migrated.siteType, SiteType.piggo);
        expect(migrated.id, config.id);
        expect(migrated.isActive, isFalse);
        expect(migrated.apiKey, isNull);
        expect(migrated.siteType.usesCookieAuthentication, isFalse);
        expect(migrated.features.supportTorrentBrowse, isTrue);
        expect(migrated.features.supportCollection, isFalse);
        expect(migrated.features.supportHistory, isFalse);
        expect(SiteAdapterFactory.createAdapter(migrated), isA<PigGoAdapter>());
      }
      expect(
        SiteConfig.fromJson({...old, 'baseUrl': 'https://example.com/'})
            .siteType,
        SiteType.nexusphpweb,
      );
    },
  );
}

class _FileDownloader with TorrentFileDownloaderMixin {}
