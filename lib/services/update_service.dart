import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'device_id_service.dart';
import 'network/network_timeout_settings.dart';

class UpdateService {
  static const String _baseUrl = 'https://ptmate.fly2sky.dpdns.org';
  static const String _lastCheckKey = 'last_update_check';
  static const String _betaOptInKey = 'enable_beta_updates';
  static const String _suppressAutoDialogKey = 'suppress_auto_update_dialog';
  static const Duration _checkInterval = Duration(hours: 24); // 24小时检查一次

  static UpdateService? _instance;
  static UpdateService get instance => _instance ??= UpdateService._();

  UpdateService._();

  static final Logger _logger = Logger();

  final Dio _dio = NetworkTimeoutSettings.instance.createDio(
    BaseOptions(
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36',
      },
    ),
  );

  /// 检查更新并上报统计信息
  Future<UpdateCheckResult?> checkForUpdates({bool force = false}) async {
    try {
      // 检查是否需要进行更新检查
      if (!force && !await _shouldCheckForUpdates()) {
        return null;
      }

      // 获取设备信息
      String deviceId = await DeviceIdService.instance.getDeviceId();
      String platform = DeviceIdService.instance.getPlatform();
      PackageInfo packageInfo = await PackageInfo.fromPlatform();

      // 读取是否接收 Beta 更新
      final betaEnabled = await isBetaOptInEnabled();

      // 构建请求数据
      Map<String, dynamic> requestData = {
        'device_id': deviceId,
        'platform': platform,
        'app_version': packageInfo.version,
        'is_beta': betaEnabled,
      };

      // 发送请求
      Response response = await _dio.post(
        '$_baseUrl/api/v1/check-update',
        data: jsonEncode(requestData),
      );

      if (response.statusCode == 200) {
        // 更新最后检查时间
        await _updateLastCheckTime();

        // 解析响应
        Map<String, dynamic> responseData = response.data;
        return UpdateCheckResult.fromJson(responseData);
      }
    } catch (e) {
      if (kDebugMode) {
        _logger.e('Update check failed: $e');
      }
      // 网络错误时静默失败，不影响应用正常使用
    }

    return null;
  }

  /// 检查是否应该进行更新检查
  Future<bool> _shouldCheckForUpdates() async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      int? lastCheck = prefs.getInt(_lastCheckKey);

      if (lastCheck == null) {
        return true; // 首次检查
      }

      DateTime lastCheckTime = DateTime.fromMillisecondsSinceEpoch(lastCheck);
      DateTime now = DateTime.now();

      return now.difference(lastCheckTime) >= _checkInterval;
    } catch (e) {
      return true; // 出错时默认检查
    }
  }

  /// 更新最后检查时间
  Future<void> _updateLastCheckTime() async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_lastCheckKey, DateTime.now().millisecondsSinceEpoch);
    } catch (e) {
      // 忽略保存错误
    }
  }

  /// 手动触发更新检查
  Future<UpdateCheckResult?> manualCheckForUpdates() async {
    return await checkForUpdates(force: true);
  }

  /// 获取上次检查时间
  Future<DateTime?> getLastCheckTime() async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      int? lastCheck = prefs.getInt(_lastCheckKey);

      if (lastCheck != null) {
        return DateTime.fromMillisecondsSinceEpoch(lastCheck);
      }
    } catch (e) {
      // 忽略错误
    }

    return null;
  }

  /// 设置服务器地址（用于配置）
  void setServerUrl(String url) {
    _dio.options.baseUrl = url;
  }

  /// 测试服务器连接
  Future<bool> testConnection() async {
    try {
      Response response = await _dio.get('$_baseUrl/health');
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }

  /// 是否开启尝鲜（beta 更新）
  Future<bool> isBetaOptInEnabled() async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_betaOptInKey) ?? false;
    } catch (e) {
      return false;
    }
  }

  /// 设置是否开启尝鲜（beta 更新）
  Future<void> setBetaOptIn(bool enabled) async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_betaOptInKey, enabled);
    } catch (e) {
      // 忽略错误
    }
  }

  /// 是否屏蔽自动更新提醒弹窗（仅影响自动检查，不影响手动“检查更新”）
  Future<bool> isAutoUpdateDialogSuppressed() async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_suppressAutoDialogKey) ?? false;
    } catch (e) {
      return false;
    }
  }

  /// 设置是否屏蔽自动更新提醒弹窗
  Future<void> setAutoUpdateDialogSuppressed(bool suppressed) async {
    try {
      SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_suppressAutoDialogKey, suppressed);
    } catch (e) {
      // 忽略错误
    }
  }
}

/// 更新检查结果
class UpdateCheckResult {
  final bool hasUpdate;
  final String? latestVersion;
  final String? releaseNotes;
  final String? downloadUrl;
  final String? androidDownloadUrl;
  final String? windowsSha256;
  final String? windowsDownloadUrl;
  final bool isPreRelease;

  UpdateCheckResult({
    required this.hasUpdate,
    this.latestVersion,
    this.releaseNotes,
    this.downloadUrl,
    this.androidDownloadUrl,
    this.windowsSha256,
    this.windowsDownloadUrl,
    this.isPreRelease = false,
  });

  factory UpdateCheckResult.fromJson(Map<String, dynamic> json) {
    final latest = json['latest_version'] as String?;
    return UpdateCheckResult(
      hasUpdate: json['has_update'] ?? false,
      latestVersion: latest,
      releaseNotes: json['release_notes'],
      downloadUrl: json['download_url'],
      androidDownloadUrl: json['android_download_url'],
      windowsSha256: json['windows_sha256'],
      windowsDownloadUrl: json['windows_download_url'],
      isPreRelease: _isPreReleaseVersion(latest),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'has_update': hasUpdate,
      'latest_version': latestVersion,
      'release_notes': releaseNotes,
      'download_url': downloadUrl,
      'android_download_url': androidDownloadUrl,
      'windows_sha256': windowsSha256,
      'windows_download_url': windowsDownloadUrl,
      'is_pre_release': isPreRelease,
    };
  }

  @override
  String toString() {
    return 'UpdateCheckResult(hasUpdate: $hasUpdate, latestVersion: $latestVersion)';
  }
}

bool _isPreReleaseVersion(String? version) {
  if (version == null) return false;
  final v = version.toLowerCase();
  // 只要包含预发布标识或带有 '-' 预发布后缀，则视为预发布
  return v.contains('-') ||
      v.contains('alpha') ||
      v.contains('beta') ||
      v.contains('rc') ||
      v.contains('preview') ||
      v.contains('pre');
}
