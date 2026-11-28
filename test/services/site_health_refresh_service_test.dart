import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/api_service.dart';
import 'package:pt_mate/services/api/mteam_adapter.dart';
import 'package:pt_mate/services/site_health_refresh_service.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  late Map<String, String> secureValues;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.instance.resetForTest();
    secureValues = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          final arguments = call.arguments as Map<dynamic, dynamic>?;
          final key = arguments?['key'] as String?;
          switch (call.method) {
            case 'write':
              secureValues[key!] = arguments!['value'] as String;
              return null;
            case 'read':
              return secureValues[key];
            case 'delete':
              secureValues.remove(key);
              return null;
            case 'readAll':
              return Map<String, String>.from(secureValues);
            default:
              return null;
          }
        });
  });

  tearDown(() async {
    await StorageService.instance.waitForPendingSecureStorageCleanup();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('未达到刷新间隔时跳过自动刷新', () async {
    await StorageService.instance.saveLastSiteHealthRefreshCheck(
      DateTime.now(),
    );

    final result = await SiteHealthRefreshService.instance.refreshIfNeeded();

    expect(result, isNull);
  });

  test('首次自动刷新在无站点时也会记录刷新时间', () async {
    final result = await SiteHealthRefreshService.instance.refreshIfNeeded();

    expect(result, isEmpty);
    expect(
      await StorageService.instance.loadLastSiteHealthRefreshCheck(),
      isNotNull,
    );
  });

  test('慢站点仍在刷新时已能从缓存读到先完成站点的新状态', () async {
    final storage = StorageService.instance;
    final api = ApiService.instance;
    addTearDown(api.clearAdapters);
    const fastSite = SiteConfig(
      id: 'fast',
      name: 'Fast',
      baseUrl: 'https://fast.example.test',
    );
    const slowSite = SiteConfig(
      id: 'slow',
      name: 'Slow',
      baseUrl: 'https://slow.example.test',
    );
    await storage.saveSiteConfigs([fastSite, slowSite]);
    await storage.saveAggregateSearchSettings(
      const AggregateSearchSettings(searchThreads: 2),
    );
    final oldStatus = HealthStatus(
      ok: true,
      username: 'old',
      updatedAt: DateTime(2020),
    ).toJson();
    await storage.saveHealthStatuses({
      fastSite.id: oldStatus,
      slowSite.id: oldStatus,
    });

    final releaseSlowResponse = Completer<void>();
    final fastStatusReported = Completer<void>();
    final fastAdapter = await api.getAdapter(fastSite) as MTeamAdapter;
    final slowAdapter = await api.getAdapter(slowSite) as MTeamAdapter;
    fastAdapter.setHttpClientAdapterForTesting(_ProfileHttpAdapter('fast-new'));
    slowAdapter.setHttpClientAdapterForTesting(
      _ProfileHttpAdapter('slow-new', ready: releaseSlowResponse.future),
    );

    final refresh = SiteHealthRefreshService.instance.refreshAllSites(
      force: true,
      persistLastRefreshTime: true,
      onStatus: (siteId, _) {
        if (siteId == fastSite.id) fastStatusReported.complete();
      },
    );
    try {
      await Future.any([fastStatusReported.future, refresh]);
      final cached = await storage.loadHealthStatuses();
      expect(cached[fastSite.id]?['username'], 'fast-new');
      expect(cached[slowSite.id]?['username'], 'old');
      expect(await storage.loadLastSiteHealthRefreshCheck(), isNull);
    } finally {
      releaseSlowResponse.complete();
      await refresh;
    }

    final cached = await storage.loadHealthStatuses();
    expect(cached[fastSite.id]?['username'], 'fast-new');
    expect(cached[slowSite.id]?['username'], 'slow-new');
    expect(await storage.loadLastSiteHealthRefreshCheck(), isNotNull);
  });
}

class _ProfileHttpAdapter implements HttpClientAdapter {
  _ProfileHttpAdapter(this.username, {this.ready});

  final String username;
  final Future<void>? ready;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await ready;
    return ResponseBody.fromString(
      jsonEncode({
        'code': '0',
        'data': {'username': username},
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
