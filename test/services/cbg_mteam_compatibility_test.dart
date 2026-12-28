import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/mteam_adapter.dart';
import 'package:pt_mate/services/site_config_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(SiteConfigService.clearAllCache);
  tearDown(SiteConfigService.clearAllCache);

  Future<MTeamAdapter> createCbgAdapter(_FixtureHttpAdapter http) async {
    final preset = SiteConfigTemplate.fromJson(
      jsonDecode(await rootBundle.loadString('assets/sites/cbg.json'))
          as Map<String, dynamic>,
    );
    final adapter = MTeamAdapter();
    await adapter.init(preset.toSiteConfig(apiKey: 'fixture-key'));
    adapter.setHttpClientAdapterForTesting(http);
    return adapter;
  }

  test('CBG resolves cover and gallery URLs, ignoring invalid entries', () async {
    final http = _FixtureHttpAdapter(host: 'api.cangbao.ge');
    final adapter = await createCbgAdapter(http);

    final result = await adapter.searchTorrents(keyword: 'fixture');

    expect(result.items, hasLength(3));
    expect(result.items[0].cover, 'https://api.cangbao.ge/img/cover.jpg');
    expect(result.items[0].imageList, [
      'https://api.cangbao.ge/img/cover.jpg',
      'https://cdn.example.test/other.jpg',
      'https://api.cangbao.ge/img/relative.jpg',
    ]);
    expect(result.items[1].cover, isEmpty);
    expect(result.items[1].imageList, isEmpty);
    expect(result.items[2].cover, isEmpty);
    expect(result.items[2].imageList, isEmpty);
    expect(http.requests, ['/api/torrent/search']);
  });

  test('CBG sends JSON for torrent detail', () async {
    final http = _FixtureHttpAdapter(
      host: 'api.cangbao.ge',
      jsonDetail: true,
    );
    final adapter = await createCbgAdapter(http);

    final detail = await adapter.fetchTorrentDetail('42');

    expect(detail.descr, 'fixture description');
    expect(http.requests, ['/api/torrent/detail']);
  });

  test('existing CBG profile resolves options without saved template ID', () async {
    final http = _FixtureHttpAdapter(host: 'api.cangbao.ge', jsonDetail: true);
    final adapter = MTeamAdapter();
    await adapter.init(
      const SiteConfig(
        id: 'existing',
        name: 'Existing custom name',
        baseUrl: 'https://api.cangbao.ge/',
        siteType: SiteType.mteam,
        apiKey: 'fixture-key',
        features: SiteFeatures(supportHistory: false),
      ),
    );
    adapter.setHttpClientAdapterForTesting(http);

    final result = await adapter.searchTorrents();
    expect(result.items.first.cover, 'https://api.cangbao.ge/img/cover.jpg');
    expect((await adapter.fetchTorrentDetail('42')).descr, 'fixture description');
  });

  test('a new compatible site is configurable without adapter changes', () async {
    final template = SiteConfigTemplate.fromJson({
      'id': 'other-compatible',
      'name': 'Other compatible site',
      'siteType': 'M-Team',
      'baseUrls': ['https://other.example.test'],
      'features': {'downloadHistory': false},
      'adapterOptions': {
        'detailRequestEncoding': 'json',
        'imageBaseUrl': 'https://images.example.test/base/',
      },
    });
    // Insert a synthetic template into the same in-memory template cache used
    // for bundled JSON. No production site entry or real credential is needed.
    final templates = await SiteConfigService.loadPresetSiteTemplates();
    templates.add(template);
    addTearDown(() => templates.remove(template));

    final http = _FixtureHttpAdapter(
      host: 'other.example.test',
      jsonDetail: true,
    );
    final adapter = MTeamAdapter();
    await adapter.init(template.toSiteConfig(apiKey: 'fixture-key'));
    adapter.setHttpClientAdapterForTesting(http);

    final result = await adapter.searchTorrents();
    expect(result.items.first.imageList, [
      'https://images.example.test/img/cover.jpg',
      'https://cdn.example.test/other.jpg',
      'https://images.example.test/base/img/relative.jpg',
    ]);
    expect((await adapter.fetchTorrentDetail('42')).descr, 'fixture description');
    expect(http.requests, ['/api/torrent/search', '/api/torrent/detail']);
  });

  for (final host in [
    'mteam.example.test',
    'api.cangbao.ge.example.test',
  ]) {
    test('unconfigured host $host resolves images and uses multipart', () async {
      final http = _FixtureHttpAdapter(host: host);
      final adapter = MTeamAdapter();
      await adapter.init(
        SiteConfig(
          id: 'fixture',
          name: 'Fixture site',
          baseUrl: 'https://$host',
          siteType: SiteType.mteam,
          templateId: 'cbg',
          apiKey: 'fixture-key',
          features: const SiteFeatures(supportHistory: false),
        ),
      );
      adapter.setHttpClientAdapterForTesting(http);

      final result = await adapter.searchTorrents();
      expect(result.items.first.cover, 'https://$host/img/cover.jpg');
      expect(result.items.first.imageList, [
        'https://$host/img/cover.jpg',
        'https://cdn.example.test/other.jpg',
        'https://$host/img/relative.jpg',
      ]);
      final detail = await adapter.fetchTorrentDetail('42');
      expect(detail.descr, 'fixture description');
      expect(http.requests, ['/api/torrent/search', '/api/torrent/detail']);
    });
  }
}

class _FixtureHttpAdapter implements HttpClientAdapter {
  _FixtureHttpAdapter({required this.host, this.jsonDetail = false});

  final String host;
  final bool jsonDetail;
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    expect(options.uri.host, host);
    expect(options.headers['x-api-key'], 'fixture-key');
    expect(options.method, 'POST');
    requests.add(options.uri.path);

    late final Map<String, dynamic> data;
    switch (options.uri.path) {
      case '/api/torrent/search':
        data = {
          'pageNumber': 1,
          'pageSize': 3,
          'totalPages': 1,
          'total': 3,
          'data': [
            {
              'id': '42',
              'name': 'fixture',
              'imageList': [
                '/img/cover.jpg',
                'https://cdn.example.test/other.jpg',
                'img/relative.jpg',
              ],
            },
            {
              'id': '43',
              'name': 'invalid images',
              'imageList': [
                null,
                '',
                '  ',
                'data:image/png;base64,A',
                '#fragment',
              ],
            },
            {'id': '44', 'name': 'no images'},
          ],
        };
      case '/api/torrent/detail':
        final bytes = await requestStream!.fold<List<int>>(
          <int>[],
          (buffer, chunk) => buffer..addAll(chunk),
        );
        final body = utf8.decode(bytes);
        if (jsonDetail) {
          expect(options.contentType, startsWith('application/json'));
          expect(jsonDecode(body), {'id': '42'});
        } else {
          expect(options.contentType, startsWith('multipart/form-data'));
          expect(options.data, isA<FormData>());
          expect(body, contains('name="id"\r\n\r\n42\r\n'));
        }
        data = {'descr': 'fixture description'};
      default:
        fail('Unexpected request: ${options.uri.path}');
    }
    return ResponseBody.fromString(
      jsonEncode({'code': '0', 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
