import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NetworkTimeoutSettings {
  static final instance = NetworkTimeoutSettings();

  static const _preferenceKey = 'network.requestTimeouts';
  static const defaultConnectSeconds = 15;
  static const defaultReceiveSeconds = 60;
  static const minSeconds = 1;
  static const maxSeconds = 300;
  static const _sendTimeout = Duration(seconds: 30);

  int _connectSeconds = defaultConnectSeconds;
  int _receiveSeconds = defaultReceiveSeconds;

  int get connectSeconds => _connectSeconds;
  int get receiveSeconds => _receiveSeconds;

  static bool isValidSeconds(int? value) =>
      value != null && value >= minSeconds && value <= maxSeconds;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.get(_preferenceKey);
    final values = _decode(stored);
    _connectSeconds = _secondsOrDefault(
      values['connectSeconds'],
      defaultConnectSeconds,
    );
    _receiveSeconds = _secondsOrDefault(
      values['receiveSeconds'],
      defaultReceiveSeconds,
    );
  }

  Future<void> save({
    required int connectSeconds,
    required int receiveSeconds,
  }) async {
    if (!isValidSeconds(connectSeconds) || !isValidSeconds(receiveSeconds)) {
      throw ArgumentError('网络超时必须在 $minSeconds–$maxSeconds 秒之间');
    }

    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(
      _preferenceKey,
      jsonEncode({
        'connectSeconds': connectSeconds,
        'receiveSeconds': receiveSeconds,
      }),
    );
    if (!saved) throw StateError('无法写入网络超时设置');

    _connectSeconds = connectSeconds;
    _receiveSeconds = receiveSeconds;
  }

  Dio createDio([BaseOptions? options]) {
    final dio = Dio(options);
    attachTo(dio);
    return dio;
  }

  void attachTo(Dio dio) => dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        options.connectTimeout = Duration(seconds: _connectSeconds);
        options.receiveTimeout = Duration(seconds: _receiveSeconds);
        options.sendTimeout = _sendTimeout;
        handler.next(options);
      },
    ),
  );

  static Map<String, dynamic> _decode(Object? value) {
    if (value is String) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map<String, dynamic>) return decoded;
      } on FormatException {
        return const {};
      }
    }
    return const {};
  }

  static int _secondsOrDefault(Object? value, int fallback) =>
      value is int && isValidSeconds(value) ? value : fallback;
}
