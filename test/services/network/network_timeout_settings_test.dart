import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/network/network_timeout_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString('ok', 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('plugins.flutter.io/shared_preferences');
  const persistedKey = 'flutter.network.requestTimeouts';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Map<String, Object> persisted;
  late bool rejectWrites;
  late NetworkTimeoutSettings settings;

  setUp(() {
    SharedPreferences.resetStatic();
    persisted = {};
    rejectWrites = false;
    settings = NetworkTimeoutSettings();
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getAll':
          return persisted;
        case 'setString':
          if (rejectWrites) return false;
          persisted[call.arguments['key'] as String] =
              call.arguments['value'] as String;
          return true;
      }
      throw MissingPluginException(call.method);
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    SharedPreferences.resetStatic();
  });

  test('an existing Dio applies new values on its next request', () async {
    await settings.load();
    final adapter = _RecordingAdapter();
    final dio = settings.createDio(
      BaseOptions(
        baseUrl: 'https://example.test',
        headers: {'Accept': 'text/plain'},
      ),
    )..httpClientAdapter = adapter;
    addTearDown(dio.close);

    await dio.get<String>('/first');
    await settings.save(connectSeconds: 1, receiveSeconds: 300);
    await dio.get<String>('/second');

    final [first, second] = adapter.requests;
    expect(first.connectTimeout, const Duration(seconds: 15));
    expect(first.receiveTimeout, const Duration(seconds: 60));
    expect(first.sendTimeout, const Duration(seconds: 30));
    expect(second.connectTimeout, const Duration(seconds: 1));
    expect(second.receiveTimeout, const Duration(seconds: 300));
    expect(second.sendTimeout, const Duration(seconds: 30));
    expect(second.uri.toString(), 'https://example.test/second');
    expect(second.headers['Accept'], 'text/plain');

    SharedPreferences.resetStatic();
    final restarted = NetworkTimeoutSettings();
    await restarted.load();
    expect(restarted.connectSeconds, 1);
    expect(restarted.receiveSeconds, 300);
  });

  test('invalid persisted values fall back to their defaults', () async {
    persisted[persistedKey] = '{"connectSeconds":0,"receiveSeconds":75}';
    await settings.load();
    expect(settings.connectSeconds, 15);
    expect(settings.receiveSeconds, 75);

    persisted[persistedKey] = 'invalid JSON';
    SharedPreferences.resetStatic();
    await settings.load();
    expect(settings.connectSeconds, 15);
    expect(settings.receiveSeconds, 60);
  });

  test('an invalid or rejected save preserves the active values', () async {
    await settings.save(connectSeconds: 20, receiveSeconds: 90);
    await expectLater(
      settings.save(connectSeconds: 0, receiveSeconds: 120),
      throwsArgumentError,
    );
    await expectLater(
      settings.save(connectSeconds: 30, receiveSeconds: 301),
      throwsArgumentError,
    );
    rejectWrites = true;
    await expectLater(
      settings.save(connectSeconds: 30, receiveSeconds: 120),
      throwsStateError,
    );
    expect(settings.connectSeconds, 20);
    expect(settings.receiveSeconds, 90);

    SharedPreferences.resetStatic();
    await settings.load();
    expect(settings.connectSeconds, 20);
    expect(settings.receiveSeconds, 90);
  });
}
