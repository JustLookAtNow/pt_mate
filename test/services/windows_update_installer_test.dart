import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/app_update_downloader.dart';
import 'package:pt_mate/services/app_update_flow_controller.dart';
import 'package:pt_mate/services/update_service.dart';
import 'package:pt_mate/services/windows_update_installer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const url =
      'https://github.com/JustLookAtNow/pt_mate/releases/download/'
      'v3.1.0-beta.1/pt_mate-3.1.0-beta.1-windows-x64.exe';
  final digest = sha256.convert([1, 2, 3]).toString();
  final metadata = {
    'has_update': true,
    'latest_version': '3.1.0-beta.1',
    'download_url': 'https://github.com/JustLookAtNow/pt_mate/releases',
    'windows_download_url': url,
    'windows_sha256': digest,
  };
  final update = UpdateCheckResult.fromJson(metadata);
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('Windows OTA requires the matching GitHub release and SHA-256', () {
    final downloader = AppUpdateDownloader.instance;
    expect(downloader.supportsInAppUpdate(update), isTrue);
    expect(update.toJson(), containsPair('windows_sha256', digest));
    expect(update.toJson(), containsPair('windows_download_url', url));
    for (final invalid in [
      url.replaceFirst('https:', 'http:'),
      url.replaceFirst('github.com', 'github.com.example'),
      url.replaceFirst('JustLookAtNow', 'other'),
      url.replaceFirst('v3.1', 'v3.2'),
      '$url.zip',
    ]) {
      expect(
        downloader.supportsInAppUpdate(
          UpdateCheckResult.fromJson({
            ...metadata,
            'windows_download_url': invalid,
          }),
        ),
        isFalse,
      );
    }
    for (final invalid in [null, '', '123', 'x' * 64]) {
      final old = UpdateCheckResult.fromJson({
        ...metadata,
        'windows_sha256': invalid,
      });
      expect(downloader.supportsInAppUpdate(old), isFalse);
      expect(downloader.resolveFallbackUrl(old), metadata['download_url']);
    }
  });

  test('corrupt installers are removed before launch', () async {
    final dir = await Directory.systemTemp.createTemp('ptmate-ota');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/update.exe').writeAsBytes([1, 2, 3]);
    await WindowsUpdateInstaller.verify(file, digest.toUpperCase());
    expect(await file.exists(), isTrue);
    await file.writeAsBytes([1]);
    await expectLater(
      WindowsUpdateInstaller.verify(file, digest),
      throwsStateError,
    );
    expect(await file.exists(), isFalse);
  });

  test(
    'Windows skips APK work, waits for authorization and allows retry',
    () async {
      const channel = MethodChannel('pt_mate/windows_update');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var launches = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'install');
        if (++launches == 1) throw PlatformException(code: 'cancelled');
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      late final AppUpdateFlowController controller;
      controller = AppUpdateFlowController(
        tryInstallDownloadedApk: (_) async => fail('unexpected APK lookup'),
        clearDownloadedApks: () async => fail('unexpected APK cleanup'),
        startUpdate:
            ({required updateResult, required onProgress, cancelToken}) async {
              onProgress(
                const AppUpdateProgress(
                  message: '授权',
                  awaitingAuthorization: true,
                ),
              );
              expect(controller.state.isRunning, isTrue);
              expect(controller.state.canCancel, isFalse);
              await WindowsUpdateInstaller.install(File('test.exe'));
            },
      );
      await controller.start(update);
      expect(controller.state.status, AppUpdateFlowStatus.failed);
      expect(controller.state.message, contains('安装已取消'));
      await controller.start(update);
      expect(controller.state.status, AppUpdateFlowStatus.installing);
      expect(launches, 2);
    },
  );
}
