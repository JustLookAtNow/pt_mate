import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pt_mate/pages/server_settings_page.dart';
import 'package:pt_mate/services/storage/storage_service.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/api_exceptions.dart';
import 'package:pt_mate/services/api/api_service.dart';
import 'package:pt_mate/services/api/mteam_adapter.dart';
import 'package:pt_mate/services/api/site_adapter.dart';

const legacy = SiteConfig(
  id: 'cbg-legacy',
  name: '我的藏宝阁',
  baseUrl: 'https://cangbao.ge/',
  siteType: SiteType.nexusphp,
  templateId: 'cbg',
  apiKey: 'obsolete-token',
  cookie: 'obsolete-cookie',
  passKey: 'obsolete-passkey',
  authKey: 'obsolete-authkey',
  userId: 'obsolete-user',
  isActive: false,
  siteColor: 0xFF123456,
  operationIntervalMs: 777,
  searchCategories: [
    SearchCategoryConfig(
      id: 'legacy-category',
      displayName: '旧分类',
      parameters: '{"cat": 1}',
    ),
  ],
  features: SiteFeatures(
    supportCollection: false,
    supportCommentDetail: false,
    supportHistory: true,
    supportTorrentBrowse: false,
    supportAdvancedSearch: false,
    showCover: false,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('旧藏宝阁同步和异步解码保留 ID 与偏好并匹配新版能力', () async {
    final json = legacy.toJson();
    final result = await SiteConfig.fromJsonAsync(json);
    expect(result.needsUpdate, isTrue);
    for (final site in [SiteConfig.fromJson(json), result.config]) {
      expect(site.id, legacy.id);
      expect(site.name, legacy.name);
      expect(site.siteColor, legacy.siteColor);
      expect(site.operationIntervalMs, legacy.operationIntervalMs);
      expect(site.isActive, isFalse);
      expect(site.baseUrl, SiteConfig.cbgApiUrl);
      expect(site.templateId, 'cbg');
      expect(site.siteType, SiteType.mteam);
      expect(site.requiresReauthorization, isTrue);
      expect(site.apiKey, isNull);
      expect(site.cookie, isNull);
      expect(site.passKey, isNull);
      expect(site.authKey, isNull);
      expect(site.userId, isNull);
      expect(site.searchCategories.map((c) => c.id), [
        'normal',
        'movie',
        'tvshow',
      ]);
      expect(site.features.supportCollection, isTrue);
      expect(site.features.supportCommentDetail, isTrue);
      expect(site.features.supportHistory, isFalse);
      expect(site.features.supportAdvancedSearch, isFalse);
      expect(site.features.supportTorrentBrowse, isFalse);
      expect(site.features.showCover, isFalse);
      expect(
        jsonDecode(jsonEncode(site.toJson()))['requiresReauthorization'],
        isTrue,
      );
      final reloaded = await SiteConfig.fromJsonAsync(site.toJson());
      expect(reloaded.needsUpdate, isFalse);
      expect(reloaded.config.toJson(), site.toJson());
    }
    expect(json['apiKey'], legacy.apiKey);
  });

  test('v2.12.3 的 cangbao 模板 ID 在同步及异步解码中升级', () async {
    final historical = {...legacy.toJson(), 'templateId': 'cangbao'};
    final loaded = await SiteConfig.fromJsonAsync(historical);
    expect(loaded.needsUpdate, isTrue);
    for (final site in [SiteConfig.fromJson(historical), loaded.config]) {
      expect(site.id, legacy.id);
      expect(site.name, legacy.name);
      expect(site.isActive, legacy.isActive);
      expect(site.siteColor, legacy.siteColor);
      expect(site.operationIntervalMs, legacy.operationIntervalMs);
      expect(site.templateId, 'cbg');
      expect(site.siteType, SiteType.mteam);
      expect(site.baseUrl, SiteConfig.cbgApiUrl);
      expect(site.requiresReauthorization, isTrue);
      expect(site.apiKey, isNull);
      expect(site.cookie, isNull);
      expect(site.passKey, isNull);
      expect(site.authKey, isNull);
      expect(site.userId, isNull);
      final reloaded = await SiteConfig.fromJsonAsync(site.toJson());
      expect(reloaded.needsUpdate, isFalse);
    }
    for (final fields in [
      {'baseUrl': 'https://cangbao.tv/'},
      {'baseUrl': 'https://cangbao.ge.example.test/'},
      {'baseUrl': 'https://cangbao.ge:444/'},
      {'baseUrl': 'https://cangbao.ge/private/'},
      {'baseUrl': 'https://example.test/'},
      {'siteType': SiteType.mteam.id},
      {'templateId': 'another-template'},
    ]) {
      final unrelated = {...historical, ...fields};
      for (final site in [
        SiteConfig.fromJson(unrelated),
        (await SiteConfig.fromJsonAsync(unrelated)).config,
      ]) {
        expect(site.baseUrl, unrelated['baseUrl']);
        expect(site.siteType.id, unrelated['siteType']);
        expect(site.requiresReauthorization, isFalse);
        expect(site.apiKey, legacy.apiKey);
      }
    }
  });

  test('只匹配旧藏宝阁地址和协议，不修改其他站点或新版配置', () async {
    for (final url in [
      'https://cangbao.ge.example.test/',
      'https://cangbao.ge:444/',
      'https://cangbao.ge/private/',
      'https://example.test/',
    ]) {
      final site = SiteConfig.fromJson({...legacy.toJson(), 'baseUrl': url});
      expect(site.baseUrl, url);
      expect(site.siteType, SiteType.nexusphp);
      expect(site.requiresReauthorization, isFalse);
      expect(site.apiKey, legacy.apiKey);
    }
    for (final templateId in ['', '-1', 'cbg']) {
      final migrated = SiteConfig.fromJson({
        ...legacy.toJson(),
        'templateId': templateId,
      });
      expect(migrated.requiresReauthorization, isTrue);
    }
    final preset = SiteConfigTemplate.fromJson(
      jsonDecode(await rootBundle.loadString('assets/sites/cbg.json'))
          as Map<String, dynamic>,
    );
    final fresh = preset.toSiteConfig(apiKey: 'new-user-token');
    final newLoaded = await SiteConfig.fromJsonAsync(fresh.toJson());
    expect(newLoaded.config.requiresReauthorization, isFalse);
    expect(newLoaded.config.apiKey, 'new-user-token');
    expect(newLoaded.config.siteType, SiteType.mteam);
    expect(newLoaded.config.features.supportHistory, isFalse);
  });

  test('新版藏宝阁关闭历史功能时仅调用搜索接口', () async {
    final preset = SiteConfigTemplate.fromJson(
      jsonDecode(await rootBundle.loadString('assets/sites/cbg.json'))
          as Map<String, dynamic>,
    );
    final adapter = MTeamAdapter();
    await adapter.init(preset.toSiteConfig(apiKey: 'synthetic-cbg-token'));
    final http = _CbgSearchHttpAdapter();
    adapter.setHttpClientAdapterForTesting(http);
    final result = await adapter.searchTorrents(keyword: 'synthetic');
    expect(result.items.single.id, 'fixture');
    expect(http.paths, ['/api/torrent/search']);
  });

  test('清理旧分类参数时保留聚合成员、分组与其它站点设置', () {
    const other = SiteSearchItem(
      id: 'other',
      additionalParams: {
        'selectedCategories': ['other-category'],
      },
    );
    const cbg = SiteSearchItem(
      id: 'cbg-legacy',
      additionalParams: {
        'selectedCategories': ['old'],
        'cat': 1,
      },
    );
    const settings = AggregateSearchSettings(
      searchThreads: 7,
      searchConfigs: [
        AggregateSearchConfig(
          id: 'custom',
          name: '常用',
          type: 'custom',
          enabledSites: [other, cbg],
          isActive: false,
        ),
        AggregateSearchConfig(
          id: 'all',
          name: '所有',
          type: 'all',
          enabledSites: [cbg],
        ),
      ],
    );
    final reset = settings.withoutSiteParameters(cbg.id);
    expect(reset.searchThreads, 7);
    expect(reset.searchConfigs.first.id, 'custom');
    expect(reset.searchConfigs.first.isActive, isFalse);
    expect(reset.searchConfigs.first.enabledSites.map((item) => item.id), [
      'other',
      'cbg-legacy',
    ]);
    expect(reset.searchConfigs.first.enabledSites.first, same(other));
    expect(
      reset.searchConfigs.first.enabledSites.last.additionalParams,
      isNull,
    );
    expect(
      reset.searchConfigs.last.enabledSites.single.additionalParams,
      isNull,
    );
    expect(
      settings.searchConfigs.first.enabledSites.last.additionalParams,
      isNotNull,
    );
  });

  testWidgets('首次弹出迁移提示，稍后处理不清除待授权状态且不重复弹窗', (tester) async {
    final pending = SiteConfig.fromJson(legacy.toJson());
    SharedPreferences.setMockInitialValues({
      StorageKeys.siteConfigs: jsonEncode([pending.toJson()]),
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () =>
                    maybePromptCbgReauthorization(context, sites: [pending]),
                child: const Text('检查'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('检查'));
    await tester.pumpAndSettle();
    expect(find.text('藏宝阁接口已升级'), findsOneWidget);
    await tester.tap(find.text('稍后处理'));
    await tester.pumpAndSettle();
    expect(
      (jsonDecode(
        prefs.getString(StorageKeys.siteConfigs)!,
      ) as List).single['requiresReauthorization'],
      isTrue,
    );
    expect(prefs.getStringList(StorageKeys.cbgReauthorizationNoticeIds), [
      pending.id,
    ]);
    await tester.tap(find.text('检查'));
    await tester.pumpAndSettle();
    expect(find.text('藏宝阁接口已升级'), findsNothing);
  });

  test('暂停授权状态阻止直接及缓存适配器访问', () async {
    final migrated = SiteConfig.fromJson(legacy.toJson());
    final contaminated = SiteConfig.fromJson({
      ...migrated.toJson(),
      'apiKey': 'accidentally-retained',
      'cookie': 'stale-cookie',
    });
    expect(contaminated.apiKey, isNull);
    expect(contaminated.cookie, isNull);
    expect(
      () => SiteAdapterFactory.createAdapter(migrated),
      throwsA(isA<SiteAuthenticationException>()),
    );
    final api = ApiService.instance;
    addTearDown(api.clearAdapters);
    await api.setActiveSite(migrated);
    expect(api.activeAdapter, isNull);
    await expectLater(
      api.getAdapter(migrated),
      throwsA(isA<SiteAuthenticationException>()),
    );
    await expectLater(
      api.genDlToken(
        id: 'example',
        url: 'https://example.test/old-url',
        siteConfig: migrated,
      ),
      throwsA(isA<SiteAuthenticationException>()),
    );
  });
}

class _CbgSearchHttpAdapter implements HttpClientAdapter {
  final paths = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.uri.path);
    expect(options.uri.host, 'api.cangbao.ge');
    expect(options.headers['x-api-key'], 'synthetic-cbg-token');
    return ResponseBody.fromString(
      jsonEncode({
        'code': '0',
        'data': {
          'pageNumber': 1,
          'pageSize': 1,
          'totalPages': 1,
          'total': 1,
          'data': [
            {'id': 'fixture', 'name': 'synthetic'},
          ],
        },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
