import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'update_service.dart';

class WindowsUpdateInstaller {
  static const _channel = MethodChannel('pt_mate/windows_update');

  static bool supports(UpdateCheckResult result) {
    final version = result.latestVersion ?? '';
    if (!RegExp(r'^[0-9A-Za-z._-]+$').hasMatch(version) ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(result.windowsSha256 ?? '')) {
      return false;
    }
    final uri = Uri.tryParse(result.windowsDownloadUrl ?? '');
    return uri != null &&
        uri.scheme == 'https' &&
        uri.authority == 'github.com' &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        uri.path ==
            '/JustLookAtNow/pt_mate/releases/download/v$version/'
                'pt_mate-$version-windows-x64.exe';
  }

  static Future<Directory> _directory() async {
    final temp = await getTemporaryDirectory();
    return Directory('${temp.path}/PTMate/updates');
  }

  static Future<File> packageFile(UpdateCheckResult result) async {
    if (!supports(result)) throw StateError('Windows 更新地址或校验信息无效');
    final dir = await (await _directory()).create(recursive: true);
    return File('${dir.path}/pt_mate-${result.latestVersion}-windows-x64.exe');
  }

  static Future<void> cleanup() async {
    try {
      final dir = await _directory();
      if (!await dir.exists()) return;
      await for (final file in dir.list(followLinks: false)) {
        if (file is File &&
            RegExp(r'^pt_mate-[0-9A-Za-z._-]+-windows-x64\.exe$')
                .hasMatch(file.uri.pathSegments.last)) {
          await file.delete();
        }
      }
    } on FileSystemException {
      // Setup may still hold the file when it relaunches PT Mate.
    }
  }

  static Future<void> verify(File file, String expected) async {
    final actual = await sha256.bind(file.openRead()).first;
    if (actual.toString() != expected.toLowerCase()) {
      await file.delete();
      throw StateError('安装包 SHA-256 校验失败');
    }
  }

  static Future<void> install(File file) async {
    try {
      await _channel.invokeMethod<void>('install', file.absolute.path);
    } on PlatformException catch (error) {
      if (error.code == 'cancelled') throw StateError('安装已取消，请重试或手动下载');
      throw StateError('无法启动安装程序，请重试或手动下载');
    }
  }
}
