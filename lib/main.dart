import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';

import 'app.dart';
import 'services/windows_update_installer.dart';
import 'services/storage/storage_service.dart';
import 'services/logging/log_file_service.dart';
import 'services/network/network_timeout_settings.dart';
import 'services/network/proxy_service.dart';

void main() async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
        await WindowsUpdateInstaller.cleanup();
      }

      String? secureStorageFailureCode;
      try {
        await StorageService.instance.initializeSecureStorage(
          trigger: SecureStorageTrigger.startup,
        );
      } on SecureStorageUnavailableException catch (error) {
        secureStorageFailureCode = error.code;
      } catch (error) {
        secureStorageFailureCode = error.runtimeType.toString();
      }

      final enabled = await StorageService.instance.loadLogToFileEnabled();
      await LogFileService.instance.init(enabled: enabled);
      await StorageService.instance.loadVisibleTags();
      await NetworkTimeoutSettings.instance.load();

      final fallbackAudit =
          StorageService.instance.androidPlaintextFallbackAuditLine;
      if (fallbackAudit != null) {
        LogFileService.instance.append(fallbackAudit);
      }

      if (secureStorageFailureCode != null) {
        LogFileService.instance.append(
          StorageService.instance.secureStorageFailureAuditLine ??
              'Secure storage '
                  'profile=${StorageService.instance.secureStorageProfile?.name ?? 'unknown'}, '
                  'state=${StorageService.instance.secureStorageState.name}, '
                  'stage=${StorageService.instance.secureStorageFailureStage?.name ?? 'unknown'}, '
                  'type=${StorageService.instance.secureStorageFailureType ?? 'unknown'}, '
                  'code=$secureStorageFailureCode',
        );
      }

      // 代理密码依赖安全存储，预检失败时不得初始化代理。
      if (StorageService.instance.canAccessSensitiveStorage) {
        try {
          await ProxyService.instance.init();
        } on SecureStorageUnavailableException catch (error) {
          ProxyService.instance
            ..isProxyEnabled = false
            ..proxyUsername = ''
            ..proxyPassword = '';
          LogFileService.instance.append(
            StorageService.instance.secureStorageFailureAuditLine ??
                'Secure storage '
                    'profile=${StorageService.instance.secureStorageProfile?.name ?? 'unknown'}, '
                    'state=${StorageService.instance.secureStorageState.name}, '
                    'stage=${StorageService.instance.secureStorageFailureStage?.name ?? 'unknown'}, '
                    'type=${StorageService.instance.secureStorageFailureType ?? 'unknown'}, '
                    'code=${error.code}',
          );
        }
      }

      runApp(const MTeamApp());
    },
    (error, stack) {
      if (!kIsWeb && kDebugMode) {
        LogFileService.instance.append('Uncaught error: $error\n$stack');
      } else if (!kIsWeb) {
        LogFileService.instance.append('Application error category=uncaught');
      }
    },
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        if (kDebugMode) {
          parent.print(zone, line);
          LogFileService.instance.append(line);
        }
      },
    ),
  );
}
