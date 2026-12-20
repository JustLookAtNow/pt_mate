import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/backup_service.dart';
import 'package:pt_mate/services/downloader/downloader_config.dart';
import 'package:pt_mate/services/network/cookie_cloud_service.dart';
import 'package:pt_mate/services/site_config_service.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/webdav_service.dart';
import 'package:pt_mate/utils/backup_migrators.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );

  late CookieCloudService service;
  final Map<String, String> secureStorage = {};

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'PT Mate',
      packageName: 'com.github.justlookatnow.ptmate',
      version: '1.3.0',
      buildNumber: '1',
      buildSignature: '',
    );
    secureStorage.clear();
    SiteConfigService.clearAllCache();
    StorageService.instance.resetForTest();
    WebDAVService.instance.resetForTest();
    service = CookieCloudService();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
          switch (methodCall.method) {
            case 'write':
              secureStorage[methodCall.arguments['key'] as String] =
                  methodCall.arguments['value'] as String;
              return null;
            case 'read':
              return secureStorage[methodCall.arguments['key'] as String];
            case 'delete':
              secureStorage.remove(methodCall.arguments['key'] as String);
              return null;
            case 'containsKey':
              return secureStorage.containsKey(
                methodCall.arguments['key'] as String,
              );
            case 'readAll':
              return Map<String, String>.from(secureStorage);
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

  test('decryptPayload should decode salted base64 payload', () {
    const uuid = 'uuid-1234';
    const password = 'secret-pass';
    const plainText = '{"example.org":"sid=abc; token=xyz"}';
    final encrypted = _encryptSalted(
      plainText,
      uuid: uuid,
      password: password,
      salt: Uint8List.fromList(List<int>.generate(8, (index) => index + 1)),
    );

    final decrypted = CookieCloudService.decryptPayload(
      encrypted,
      uuid: uuid,
      password: password,
    );

    expect(decrypted, plainText);
  });

  test('buildSyncPlan should classify update/addition/unknown', () async {
    await StorageService.instance.saveSiteConfigs([
      const SiteConfig(
        id: 'local-site',
        name: 'Local Site',
        baseUrl: 'https://local.example.org',
        cookie: 'sid=old',
        siteType: SiteType.nexusphpweb,
      ),
    ]);

    final templates = await SiteConfigService.loadPresetSiteTemplates();
    final template = templates.firstWhere(
      (item) =>
          item.baseUrls.isNotEmpty && item.siteType == SiteType.nexusphpweb,
      orElse: () => throw StateError('No NexusPHPWeb template available'),
    );
    final templateHost = Uri.parse(template.baseUrls.first).host;

    final plan = await service.buildSyncPlan({
      'local.example.org': 'sid=new',
      templateHost: 'tid=123',
      'unknown.example.net': 'uid=777',
    });

    expect(plan.updates, hasLength(1));
    expect(plan.updates.first.site?.id, 'local-site');
    expect(plan.additions, hasLength(1));
    expect(plan.additions.first.template?.id, template.id);
    expect(plan.unknown, hasLength(1));
    expect(plan.unknown.first.host, 'unknown.example.net');
  });

  test('buildSyncPlan should skip NexusPHP api sites like PTSKit', () async {
    await StorageService.instance.saveSiteConfigs([
      const SiteConfig(
        id: 'ptskit',
        name: 'PTSKit',
        baseUrl: 'https://www.ptskit.org/',
        cookie: 'sid=old',
        siteType: SiteType.nexusphp,
        templateId: 'ptskit',
      ),
    ]);

    final plan = await service.buildSyncPlan({
      '.www.ptskit.org': 'sid=dot-www',
      'www.ptskit.org': 'sid=www',
      'ptskit.org': 'sid=root',
    });

    expect(plan.updates, isEmpty);
    expect(plan.additions, isEmpty);
    expect(plan.unknown, isEmpty);
  });

  test('buildSyncPlan should merge parent and exact host cookies', () async {
    await StorageService.instance.saveSiteConfigs([
      const SiteConfig(
        id: 'hddolby',
        name: 'HDDolby',
        baseUrl: 'https://www.hddolby.com/',
        cookie: 'old=1',
        siteType: SiteType.nexusphpweb,
        templateId: 'hddolby',
      ),
    ]);

    final plan = await service.buildSyncPlan({
      '.hddolby.com': 'parent=1; same=parent',
      'hddolby.com': 'root=1',
      'www.hddolby.com': 'same=exact; exact=1',
    });

    expect(plan.updates, hasLength(1));
    expect(plan.additions, isEmpty);
    expect(plan.unknown, isEmpty);
    expect(plan.updates.first.host, 'www.hddolby.com');
    expect(_cookieMap(plan.updates.first.cookie), {
      'parent': '1',
      'same': 'exact',
      'root': '1',
      'exact': '1',
    });
  });

  test('buildSyncPlan should recommend Gazelle templates', () async {
    final templates = await SiteConfigService.loadPresetSiteTemplates();
    final template = templates.firstWhere(
      (item) => item.baseUrls.isNotEmpty && item.siteType == SiteType.gazelle,
      orElse: () => throw StateError('No Gazelle template available'),
    );
    final host = Uri.parse(template.baseUrls.first).host;

    final plan = await service.buildSyncPlan({host: 'session=abc'});

    expect(plan.updates, isEmpty);
    expect(plan.additions, hasLength(1));
    expect(plan.additions.first.template?.id, template.id);
    expect(plan.unknown, isEmpty);
  });

  test('buildSyncPlan should update generic Web cookie sites', () async {
    await StorageService.instance.saveSiteConfigs([
      const SiteConfig(
        id: 'web-site',
        name: 'Web Site',
        baseUrl: 'https://web.example.org/',
        cookie: 'sid=old',
        siteType: SiteType.web,
      ),
    ]);

    final plan = await service.buildSyncPlan({'web.example.org': 'sid=new'});

    expect(plan.updates, hasLength(1));
    expect(plan.updates.single.site?.id, 'web-site');
    expect(plan.updates.single.cookie, 'sid=new');
  });

  test(
    'concurrent restore and Cookie Cloud apply preserve the restored site set',
    () async {
      const original = SiteConfig(
        id: 'site-a',
        name: 'Site A',
        baseUrl: 'https://a.example.org',
        cookie: 'cookie-old',
        siteType: SiteType.nexusphpweb,
      );
      const restoredOnly = SiteConfig(
        id: 'site-b',
        name: 'Site B',
        baseUrl: 'https://b.example.org',
        cookie: 'cookie-b',
        siteType: SiteType.nexusphpweb,
      );
      await StorageService.instance.saveSiteConfigs(const [original]);
      await StorageService.instance.waitForPendingSecureStorageCleanup();

      final writeStarted = Completer<void>();
      final releaseWrite = Completer<void>();
      var blockedWrite = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
            switch (methodCall.method) {
              case 'write':
                if (!blockedWrite) {
                  blockedWrite = true;
                  writeStarted.complete();
                  await releaseWrite.future;
                }
                secureStorage[methodCall.arguments['key'] as String] =
                    methodCall.arguments['value'] as String;
                return null;
              case 'read':
                return secureStorage[methodCall.arguments['key'] as String];
              case 'delete':
                secureStorage.remove(methodCall.arguments['key'] as String);
                return null;
              case 'containsKey':
                return secureStorage.containsKey(
                  methodCall.arguments['key'] as String,
                );
              case 'readAll':
                return Map<String, String>.from(secureStorage);
              default:
                return null;
            }
          });

      final restore = StorageService.instance.saveSiteConfigs(const [
        original,
        restoredOnly,
      ]);
      await writeStarted.future.timeout(const Duration(seconds: 2));

      const candidate = CookieCloudCandidate(
        type: CookieCloudCandidateType.updateExisting,
        host: 'a.example.org',
        cookie: 'cookie-cloud-new',
        site: original,
      );
      const plan = CookieCloudSyncPlan(
        updates: [candidate],
        additions: [],
        unknown: [],
      );
      final apply = service.applyPlan(
        plan,
        selectedUpdates: const {candidate},
        selectedAdditions: const {},
      );

      releaseWrite.complete();
      await restore.timeout(const Duration(seconds: 2));
      final result = await apply.timeout(const Duration(seconds: 2));
      final finalSites = await StorageService.instance.loadSiteConfigs();

      expect(result.updatedCount, 1);
      expect(
        finalSites.map((site) => site.id),
        containsAll(['site-a', 'site-b']),
      );
      expect(
        finalSites.firstWhere((site) => site.id == 'site-a').cookie,
        'cookie-cloud-new',
      );
    },
  );

  test(
    'save and load cookie cloud config should persist secure password',
    () async {
      await StorageService.instance.saveCookieCloudConfig(
        const CookieCloudConfig(
          url: 'https://cookie.example.com',
          uuid: 'uuid-1',
          password: 'pwd-1',
          autoSyncEnabled: true,
          syncIntervalMinutes: 120,
        ),
      );

      final loaded = await StorageService.instance.loadCookieCloudConfig();
      expect(loaded.url, 'https://cookie.example.com');
      expect(loaded.uuid, 'uuid-1');
      expect(loaded.password, 'pwd-1');
      expect(loaded.autoSyncEnabled, isTrue);
      expect(loaded.syncIntervalMinutes, 120);
    },
  );

  test('BackupService should export and restore CookieCloudConfig', () async {
    final storage = StorageService.instance;
    await storage.saveCookieCloudConfig(
      const CookieCloudConfig(
        url: 'https://backup-test.cloud',
        uuid: 'uuid-backup',
        password: 'pass-backup',
        autoSyncEnabled: true,
        syncIntervalMinutes: 180,
        lastSyncSummary: 'Success-backup',
      ),
    );

    final backupService = BackupService(storage);
    final backupData = await backupService.createBackup();

    expect(backupData.version, '1.4.0');
    expect(backupData.data.containsKey('cookieCloudConfig'), isTrue);

    final exportedJson =
        backupData.data['cookieCloudConfig'] as Map<String, dynamic>;
    expect(exportedJson['url'], 'https://backup-test.cloud');
    expect(exportedJson['uuid'], 'uuid-backup');
    expect(exportedJson['password'], 'pass-backup');
    expect(exportedJson['autoSyncEnabled'], isTrue);
    expect(exportedJson['syncIntervalMinutes'], 180);
    expect(exportedJson['lastSyncSummary'], 'Success-backup');

    // 清空当前存储，用于测试恢复
    await storage.waitForPendingSecureStorageCleanup();
    storage.resetForTest();

    final restoreResult = await backupService.restoreBackup(backupData);
    expect(restoreResult.success, isTrue);

    final restored = await storage.loadCookieCloudConfig();
    expect(restored.url, 'https://backup-test.cloud');
    expect(restored.uuid, 'uuid-backup');
    expect(restored.password, 'pass-backup');
    expect(restored.autoSyncEnabled, isTrue);
    expect(restored.syncIntervalMinutes, 180);
    expect(restored.lastSyncSummary, 'Success-backup');
  });

  test(
    'BackupService 1.4 exports and restores device and WebDAV secrets',
    () async {
      final storage = StorageService.instance;
      const current = WebDAVConfig(
        id: 'webdav-current',
        name: 'Current',
        serverUrl: 'https://dav.example/current',
        username: 'current-user',
        isEnabled: true,
      );
      const history = WebDAVConfig(
        id: 'webdav-history',
        name: 'History',
        serverUrl: 'https://dav.example/history',
        username: 'history-user',
      );
      await storage.saveDeviceId('device-migration-id');
      await WebDAVService.instance.saveConfig(
        current,
        password: 'current-password',
      );
      await WebDAVService.instance.saveConfigHistory(const [history]);
      await storage.saveWebDAVPassword(history.id, 'history-password');

      final backup = await BackupService(storage).createBackup();

      expect(backup.version, '1.4.0');
      expect(backup.data['deviceId'], 'device-migration-id');
      expect(
        (backup.data['webdavConfig'] as Map<String, dynamic>)['id'],
        current.id,
      );
      expect(
        (backup.data['webdavConfigHistory'] as List).single['id'],
        history.id,
      );
      expect(backup.data['webdavPasswords'], <String, String>{
        current.id: 'current-password',
        history.id: 'history-password',
      });

      SharedPreferences.setMockInitialValues({});
      secureStorage.clear();
      storage.resetForTest();
      WebDAVService.instance.resetForTest();
      final restored = await BackupService(storage).restoreBackup(backup);
      expect(restored.success, isTrue);
      expect(await storage.loadDeviceId(), 'device-migration-id');
      expect(await storage.loadWebDAVPassword(current.id), 'current-password');
      expect(await storage.loadWebDAVPassword(history.id), 'history-password');
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString(StorageKeys.webdavConfig)!)['id'],
        current.id,
      );
      expect(
        (jsonDecode(
          prefs.getString(StorageKeys.webdavConfigHistory)!,
        ) as List).single['id'],
        history.id,
      );
    },
  );

  test(
    'BackupService migrates an embedded downloader password on restore',
    () async {
      const downloaderId = 'legacy-backup-downloader';
      const config = QbittorrentConfig(
        id: downloaderId,
        name: 'Legacy Backup Downloader',
        host: 'downloader.example.com',
        port: 8080,
        username: 'user',
        password: 'legacy-embedded-password',
      );
      final backupData = BackupData(
        version: BackupVersion.current,
        timestamp: DateTime(2026, 7, 20),
        appVersion: '2.27.0',
        data: {
          'downloaderConfigs': [config.toJson()],
          'defaultDownloaderId': downloaderId,
          'downloaderPasswords': <String, String>{},
        },
      );

      final result = await BackupService(StorageService.instance)
          .restoreBackup(backupData);

      expect(result.success, isTrue, reason: result.message);
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(
        prefs.getString(StorageKeys.downloaderConfigs)!,
      ) as List<dynamic>;
      final storedConfig = stored.single as Map<String, dynamic>;
      final nested = storedConfig['config'] as Map<String, dynamic>;
      expect(nested.containsKey('password'), isFalse);
      expect(
        await StorageService.instance.loadDownloaderPassword(downloaderId),
        'legacy-embedded-password',
      );
      expect(
        await StorageService.instance.loadDefaultDownloaderId(),
        downloaderId,
      );
    },
  );

  test('BackupService rejects conflicting downloader password sources before writing', () async {
    const downloaderId = 'conflicting-backup-downloader';
    const config = QbittorrentConfig(
      id: downloaderId,
      name: 'Conflicting Backup Downloader',
      host: 'downloader.example.com',
      port: 8080,
      username: 'user',
      password: 'embedded-password',
    );
    final backupData = BackupData(
      version: BackupVersion.current,
      timestamp: DateTime(2026, 7, 20),
      appVersion: '2.27.0',
      data: {
        'downloaderConfigs': [config.toJson()],
        'defaultDownloaderId': downloaderId,
        'downloaderPasswords': const <String, String>{
          downloaderId: 'separate-password',
        },
      },
    );

    var resetCalled = false;
    final result = await BackupService(StorageService.instance).restoreBackup(
      backupData,
      onBeforeRestore: () async {
        resetCalled = true;
      },
    );

    expect(result.success, isFalse);
    expect(resetCalled, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(StorageKeys.downloaderConfigs), isFalse);
    expect(
      await StorageService.instance.loadDownloaderPassword(downloaderId),
      isNull,
    );
  });

  for (final invalidData in <Map<String, dynamic>>[
    {'siteConfigs': 'not-a-list'},
    {
      'userPreferences': {'dynamicColor': 'not-a-bool'},
    },
    {
      'userPreferences': {
        'proxy': {'port': 'not-an-int'},
      },
    },
  ]) {
    test(
      'invalid backup $invalidData never invokes destructive reset',
      () async {
        var resetCalled = false;
        final backup = BackupData(
          version: BackupVersion.current,
          timestamp: DateTime(2026),
          appVersion: 'test',
          data: invalidData,
        );
        final result = await BackupService(StorageService.instance)
            .restoreBackup(
              backup,
              onBeforeRestore: () async {
                resetCalled = true;
              },
            );
        expect(result.success, isFalse);
        expect(resetCalled, isFalse);
        expect(secureStorage, isEmpty);
      },
    );
  }

  test(
    'valid backup invokes reset before writing and restores passwords',
    () async {
      var resetCalled = false;
      final backup = BackupData(
        version: BackupVersion.current,
        timestamp: DateTime(2026),
        appVersion: 'test',
        data: {
          'userPreferences': {
            'proxy': {'password': 'restored-password'},
          },
        },
      );
      final result = await BackupService(StorageService.instance).restoreBackup(
        backup,
        onBeforeRestore: () async {
          expect(secureStorage, isEmpty);
          resetCalled = true;
          await StorageService.instance.initializeSecureStorage();
        },
      );
      expect(resetCalled, isTrue);
      expect(result.success, isTrue);
      expect(
        await StorageService.instance.loadProxyPassword(),
        'restored-password',
      );
    },
  );

  test('备份恢复保留主题和跟随系统深色模式的选择', () async {
    final storage = StorageService.instance;
    final service = BackupService(storage);
    await storage.saveThemeMode('blue');
    await storage.saveFollowSystemDark(false);
    final backup = await service.createBackup();
    await storage.saveThemeMode('moon');
    await storage.saveFollowSystemDark(true);
    final result = await service.restoreBackup(backup);
    expect(result.success, isTrue, reason: result.message);
    expect(await storage.loadThemeMode(), 'blue');
    expect(await storage.loadFollowSystemDark(), isFalse);
  });

  test('自动站点标签开关默认关闭，重新读取时保留保存值', () async {
    final storage = StorageService.instance;
    expect(await storage.loadAutoAddSiteTag(), isFalse);
    await storage.saveAutoAddSiteTag(true);
    storage.resetForTest();
    expect(await storage.loadAutoAddSiteTag(), isTrue);
    await storage.saveAutoAddSiteTag(false);
    expect(await storage.loadAutoAddSiteTag(), isFalse);
  });

  for (final enabled in [false, true]) {
    test('备份和恢复自动站点标签开关：$enabled', () async {
      final storage = StorageService.instance;
      final backupService = BackupService(storage);
      await storage.saveAutoAddSiteTag(enabled);
      final backup = await backupService.createBackup();
      final preferences =
          backup.data['userPreferences'] as Map<String, dynamic>;
      final downloadSettings =
          preferences['defaultDownloadSettings'] as Map<String, dynamic>;
      expect(downloadSettings['autoAddSiteTag'], enabled);

      await storage.saveAutoAddSiteTag(!enabled);
      final result = await backupService.restoreBackup(backup);
      expect(result.success, isTrue, reason: result.message);
      expect(await storage.loadAutoAddSiteTag(), enabled);
    });
  }

  test('恢复缺少自动站点标签字段的旧备份时默认关闭', () async {
    final storage = StorageService.instance;
    final backupService = BackupService(storage);
    final backup = await backupService.createBackup();
    final preferences = backup.data['userPreferences'] as Map<String, dynamic>;
    final downloadSettings =
        preferences['defaultDownloadSettings'] as Map<String, dynamic>;
    downloadSettings.remove('autoAddSiteTag');

    await storage.saveAutoAddSiteTag(true);
    final result = await backupService.restoreBackup(backup);
    expect(result.success, isTrue, reason: result.message);
    expect(await storage.loadAutoAddSiteTag(), isFalse);
  });

  for (final mode in TorrentSwipeMode.values) {
    test('滑动模式备份序列化后恢复：${mode.name}', () async {
      final storage = StorageService.instance;
      final backupService = BackupService(storage);
      await storage.saveTorrentSwipeMode(mode);
      final backup = await backupService.createBackup();
      final preferences =
          backup.data['userPreferences'] as Map<String, dynamic>;
      expect(preferences['torrentSwipeMode'], mode.name);
      expect(backup.version, '1.4.0');
      await storage.saveTorrentSwipeMode(
        mode == TorrentSwipeMode.revealButtons
            ? TorrentSwipeMode.swipeActions
            : TorrentSwipeMode.revealButtons,
      );
      final serialized = BackupData.fromJson(
        jsonDecode(jsonEncode(backup.toJson())) as Map<String, dynamic>,
      );
      final result = await backupService.restoreBackup(serialized);
      expect(result.success, isTrue, reason: result.message);
      expect(await storage.loadTorrentSwipeMode(), mode);
    });
  }

  for (final removePreferences in [false, true]) {
    test('旧备份缺少滑动模式时恢复按钮模式，缺少偏好块：$removePreferences', () async {
      final storage = StorageService.instance;
      final backupService = BackupService(storage);
      final backup = await backupService.createBackup();
      if (removePreferences) {
        backup.data.remove('userPreferences');
      } else {
        (backup.data['userPreferences'] as Map<String, dynamic>).remove(
          'torrentSwipeMode',
        );
      }
      await storage.saveTorrentSwipeMode(TorrentSwipeMode.swipeActions);
      final result = await backupService.restoreBackup(backup);
      expect(result.success, isTrue, reason: result.message);
      expect(
        await storage.loadTorrentSwipeMode(),
        TorrentSwipeMode.revealButtons,
      );
    });
  }

  for (final invalid in <Object?>['unknown', true, 1, null]) {
    test('非法滑动模式在恢复写入前拒绝：$invalid', () async {
      final storage = StorageService.instance;
      final backupService = BackupService(storage);
      final backup = await backupService.createBackup();
      (backup.data['userPreferences']
              as Map<String, dynamic>)['torrentSwipeMode'] =
          invalid;
      await storage.saveTorrentSwipeMode(TorrentSwipeMode.swipeActions);
      var beforeRestoreCalled = false;
      final result = await backupService.restoreBackup(
        backup,
        onBeforeRestore: () async => beforeRestoreCalled = true,
      );
      expect(result.success, isFalse);
      expect(beforeRestoreCalled, isFalse);
      expect(
        await storage.loadTorrentSwipeMode(),
        TorrentSwipeMode.swipeActions,
      );
    });
  }

  test('自动站点标签备份字段类型错误时在恢复前拒绝并保留现有值', () async {
    final storage = StorageService.instance;
    final backupService = BackupService(storage);
    await storage.saveAutoAddSiteTag(true);
    final backup = await backupService.createBackup();
    final preferences = backup.data['userPreferences'] as Map<String, dynamic>;
    final downloadSettings =
        preferences['defaultDownloadSettings'] as Map<String, dynamic>;
    downloadSettings['autoAddSiteTag'] = 'true';
    var resetCalled = false;

    final result = await backupService.restoreBackup(
      backup,
      onBeforeRestore: () async => resetCalled = true,
    );
    expect(result.success, isFalse);
    expect(resetCalled, isFalse);
    expect(await storage.loadAutoAddSiteTag(), isTrue);
  });

  test('BackupService refuses to generate an empty backup from corrupt downloader JSON', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(StorageKeys.downloaderConfigs, '{corrupt-json');

    await expectLater(
      BackupService(StorageService.instance).createBackup(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'downloader_config_load_failed',
        ),
      ),
    );
  });

  test(
    'BackupMigrationManager should migrate v1.2.0 to v1.3.0 gracefully',
    () async {
      final legacyBackup = {
        'version': '1.2.0',
        'timestamp': DateTime.now().toIso8601String(),
        'appVersion': '1.0.0',
        'data': {
          'siteConfigs': [],
          'activeSiteId': null,
          'downloaderConfigs': [],
          'defaultDownloaderId': null,
          'downloaderPasswords': {},
          'userPreferences': {},
          'downloaderCategoriesCache': {},
          'downloaderTagsCache': {},
          'aggregateSearchSettings': {
            'shortcutType': 'none',
            'searchTimeout': 15,
            'aggregateSearchConfigs': [],
          },
        },
      };

      final migrated = BackupMigrationManager.migrate(legacyBackup, '1.3.0');
      expect(migrated['version'], '1.3.0');
      expect(
        migrated['data']['cookieCloudConfig'],
        isNull,
      ); // 1.2.0 备份中不包含此字段，完美兼容
    },
  );

  test(
    'BackupMigrationManager should migrate v1.3.0 to v1.4.0 with safe defaults',
    () async {
      final legacyBackup = {
        'version': '1.3.0',
        'timestamp': DateTime.now().toIso8601String(),
        'appVersion': '2.28.0',
        'data': {'siteConfigs': <dynamic>[], 'cookieCloudConfig': null},
      };

      final migrated = BackupMigrationManager.migrate(legacyBackup, '1.4.0');
      final migratedData = migrated['data'] as Map<String, dynamic>;
      expect(migrated['version'], '1.4.0');
      expect(migratedData['deviceId'], isNull);
      expect(migratedData['webdavConfig'], isNull);
      expect(migratedData['webdavConfigHistory'], isEmpty);
      expect(migratedData['webdavPasswords'], isEmpty);
    },
  );
}

Map<String, String> _cookieMap(String cookie) {
  final result = <String, String>{};
  for (final part in cookie.split(';')) {
    final trimmed = part.trim();
    final index = trimmed.indexOf('=');
    if (index <= 0) continue;
    result[trimmed.substring(0, index)] = trimmed.substring(index + 1);
  }
  return result;
}

String _encryptSalted(
  String plainText, {
  required String uuid,
  required String password,
  required Uint8List salt,
}) {
  final keySeed = crypto.md5
      .convert(utf8.encode('$uuid-$password'))
      .toString()
      .substring(0, 16);
  final keyIv = CookieCloudService.deriveOpenSslKeyIv(
    utf8.encode(keySeed),
    salt,
    keyLength: 32,
    ivLength: 16,
  );
  final key = encrypt.Key(Uint8List.fromList(keyIv.sublist(0, 32)));
  final iv = encrypt.IV(Uint8List.fromList(keyIv.sublist(32, 48)));
  final encrypter = encrypt.Encrypter(
    encrypt.AES(key, mode: encrypt.AESMode.cbc, padding: 'PKCS7'),
  );
  final encrypted = encrypter.encrypt(plainText, iv: iv).bytes;
  return base64Encode([...utf8.encode('Salted__'), ...salt, ...encrypted]);
}
