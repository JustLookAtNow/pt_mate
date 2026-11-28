import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_parser/http_parser.dart';
import 'package:image/image.dart' as img;
import 'package:pt_mate/services/image_disk_cache.dart';
import 'package:pt_mate/services/image_disk_cache_io.dart';
import 'package:pt_mate/services/image_http_client.dart';

Uint8List _png(int red) {
  final image = img.Image(width: 1, height: 1);
  image.setPixelRgb(0, 0, red, 0, 0);
  return img.encodePng(image);
}

final _firstPng = _png(20);
final _secondPng = _png(40);

Future<void> _put(ImageDiskCache cache, String key, List<int> bytes) {
  return cache.put(
    key,
    CachedImage(
      Uint8List.fromList(bytes),
      clock.now().add(const Duration(days: 1)),
    ),
    url: key.split('|').first,
  );
}

class _FakeHttpClientAdapter implements HttpClientAdapter {
  int requestCount = 0;
  final Map<String, List<int>> responses = {};
  final List<RequestOptions> capturedRequests = [];
  Map<String, List<String>> responseHeaders = {};
  Completer<void>? blocker;
  bool shouldFail = false;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    capturedRequests.add(options);
    if (blocker != null) {
      await blocker!.future;
    }
    if (shouldFail) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: 'network error',
      );
    }
    final bytes = responses[options.path] ?? _firstPng;
    return ResponseBody.fromBytes(bytes, 200, headers: responseHeaders);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('IoImageDiskCache', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('pt_mate_img_cache_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('支持持久化写入并在重建实例后命中', () async {
      final cache1 = IoImageDiskCache(
        maxCount: 1000,
        maxBytes: 500 * 1024 * 1024,
        directoryPathProvider: () async => tempDir.path,
        persistDebounce: Duration.zero,
      );

      await _put(cache1, 'https://example.com/a.jpg||0', [10, 20, 30, 40]);
      expect(await cache1.getCount(), 1);
      expect(await cache1.getTotalBytes(), 4);

      // 模拟应用重启：新建实例读取同一缓存目录
      final cache2 = IoImageDiskCache(
        maxCount: 1000,
        maxBytes: 500 * 1024 * 1024,
        directoryPathProvider: () async => tempDir.path,
        persistDebounce: Duration.zero,
      );
      final data = (await cache2.get('https://example.com/a.jpg||0'))?.bytes;
      expect(data, Uint8List.fromList([10, 20, 30, 40]));
      expect(await cache2.getCount(), 1);
      expect(await cache2.getTotalBytes(), 4);
    });

    test('超出数量上限时按 LRU 淘汰最久未访问的图片', () async {
      final cache = IoImageDiskCache(
        maxCount: 3,
        maxBytes: 1024,
        directoryPathProvider: () async => tempDir.path,
        persistDebounce: Duration.zero,
      );

      await _put(cache, 'k1||0', [1]);
      await _put(cache, 'k2||0', [2]);
      await _put(cache, 'k3||0', [3]);

      // 访问 k1 使其成为最近使用，最久未使用变为 k2
      expect((await cache.get('k1||0'))?.bytes, Uint8List.fromList([1]));

      await _put(cache, 'k4||0', [4]);

      expect(await cache.getCount(), 3);
      expect((await cache.get('k2||0'))?.bytes, isNull);
      expect((await cache.get('k1||0'))?.bytes, Uint8List.fromList([1]));
      expect((await cache.get('k3||0'))?.bytes, Uint8List.fromList([3]));
      expect((await cache.get('k4||0'))?.bytes, Uint8List.fromList([4]));
    });

    test('超出字节数上限时按 LRU 严格控制总大小', () async {
      final cache = IoImageDiskCache(
        maxCount: 100,
        maxBytes: 10,
        directoryPathProvider: () async => tempDir.path,
        persistDebounce: Duration.zero,
      );

      await _put(cache, 'k1||0', List.filled(4, 1));
      await _put(cache, 'k2||0', List.filled(4, 2));
      expect(await cache.getTotalBytes(), 8);

      // 写入 5 字节需要淘汰 k1（4 字节），剩余 4 + 5 = 9 <= 10
      await _put(cache, 'k3||0', List.filled(5, 3));

      expect(await cache.getCount(), 2);
      expect(await cache.getTotalBytes(), 9);
      expect((await cache.get('k1||0'))?.bytes, isNull);
      expect(
        (await cache.get('k2||0'))?.bytes,
        Uint8List.fromList(List.filled(4, 2)),
      );
      expect(
        (await cache.get('k3||0'))?.bytes,
        Uint8List.fromList(List.filled(5, 3)),
      );
    });

    test('索引损坏与残留临时文件能在启动对账时自愈', () async {
      final cache1 = IoImageDiskCache(
        maxCount: 10,
        maxBytes: 1024,
        directoryPathProvider: () async => tempDir.path,
        persistDebounce: Duration.zero,
      );
      await _put(cache1, 'k1||0', [7, 8, 9]);

      final cacheSubDir = Directory(
        '${tempDir.path}${Platform.pathSeparator}image_cache',
      );
      // 写入损坏的索引和残留 .tmp 文件
      File('${cacheSubDir.path}${Platform.pathSeparator}index.json')
          .writeAsStringSync('{invalid-json');
      final staleTmp = File(
        '${cacheSubDir.path}${Platform.pathSeparator}broken.tmp',
      )..writeAsBytesSync([1, 2]);

      final cache2 = IoImageDiskCache(
        maxCount: 10,
        maxBytes: 1024,
        directoryPathProvider: () async => tempDir.path,
        persistDebounce: Duration.zero,
      );

      expect((await cache2.get('k1||0'))?.bytes, Uint8List.fromList([7, 8, 9]));
      expect(await cache2.getCount(), 1);
      expect(staleTmp.existsSync(), isFalse);
    });

    test('支持按 URL 前缀清理并支持全量 clear', () async {
      final cache = IoImageDiskCache(
        maxCount: 10,
        maxBytes: 1024,
        directoryPathProvider: () async => tempDir.path,
        persistDebounce: Duration.zero,
      );

      await _put(cache, 'https://a.com/1.jpg|https://a.com/|111', [1, 2]);
      await _put(cache, 'https://a.com/1.jpg|https://b.com/|222', [3, 4]);
      await _put(cache, 'https://a.com/2.jpg|https://a.com/|111', [5, 6]);

      await cache.removeByUrlPrefix('https://a.com/1.jpg');
      expect(await cache.getCount(), 1);
      expect(
        (await cache.get('https://a.com/2.jpg|https://a.com/|111'))?.bytes,
        Uint8List.fromList([5, 6]),
      );

      await cache.clear();
      expect(await cache.getCount(), 0);
      expect(await cache.getTotalBytes(), 0);
    });

    test('重启后能按 URL 清理尚未写入索引的所有变体', () async {
      const url = 'https://a.com/cover.jpg';
      const firstKey = '$url|https://a.com/|111';
      const secondKey = '$url|https://b.com/|222';
      const otherKey = 'https://a.com/cover.jpg2||0';
      final before = IoImageDiskCache(
        maxCount: 10,
        maxBytes: 1024,
        directoryPathProvider: () async => tempDir.path,
      );
      addTearDown(before.flush);

      await _put(before, firstKey, [1]);
      await _put(before, secondKey, [2]);
      await _put(before, otherKey, [3]);
      final rawIndex = File('${tempDir.path}/image_cache/index.json');
      expect(jsonDecode(await rawIndex.readAsString())['entries'], isEmpty);

      final after = IoImageDiskCache(
        maxCount: 10,
        maxBytes: 1024,
        directoryPathProvider: () async => tempDir.path,
        persistDebounce: Duration.zero,
      );
      await after.removeByUrlPrefix(url);
      expect(await after.getCount(), 1);
      expect(await after.get(firstKey), isNull);
      expect(await after.get(secondKey), isNull);
      expect((await after.get(otherKey))?.bytes, [3]);
    });

    test('启动时清理缺少过期时间的旧格式文件', () async {
      final subDir = await Directory('${tempDir.path}/image_cache').create();
      final oldFile = File('${subDir.path}/${'a' * 64}.cache');
      await oldFile.writeAsBytes(_firstPng);
      final indexFile = File('${subDir.path}/index.json');
      await indexFile.writeAsString('{"version":1,"entries":[]}');

      final cache = IoImageDiskCache(
        maxCount: 10,
        maxBytes: 1024,
        directoryPathProvider: () async => tempDir.path,
      );
      expect(await cache.getCount(), 0);
      expect(await oldFile.exists(), isFalse);
      expect(jsonDecode(await indexFile.readAsString())['version'], 2);
    });

    test('无法获取缓存目录时静默降级为不缓存', () async {
      final cache = IoImageDiskCache(
        maxCount: 10,
        maxBytes: 1024,
        directoryPathProvider: () async => throw Exception('no channel'),
      );

      await _put(cache, 'k1||0', [1, 2, 3]);
      expect((await cache.get('k1||0'))?.bytes, isNull);
      expect(await cache.getCount(), 0);
      expect(await cache.getTotalBytes(), 0);
    });
  });

  group('ImageHttpClient 二级缓存', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('pt_mate_http_img_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    ImageDiskCache createTestDiskCache() {
      return createImageDiskCache(
        maxCount: 1000,
        maxBytes: 500 * 1024 * 1024,
        directoryPathProvider: () async => tempDir.path,
        persistDebounce: Duration.zero,
      );
    }

    ImageHttpClient createClient(_FakeHttpClientAdapter adapter) {
      return ImageHttpClient.forTesting(
        dio: Dio()..httpClientAdapter = adapter,
        diskCache: createTestDiskCache(),
      );
    }

    test('L1 内存淘汰后仍命中 L2 硬盘缓存，重启后无需重新联网', () async {
      final adapter1 = _FakeHttpClientAdapter();
      final dio1 = Dio()..httpClientAdapter = adapter1;
      final client1 = ImageHttpClient.forTesting(
        dio: dio1,
        diskCache: createTestDiskCache(),
      );

      // 连续请求 105 张图，超出 L1 的 100 张上限，前几张会从 L1 淘汰但仍在 L2（1000 张上限）
      for (var i = 0; i < 105; i++) {
        final url = 'https://img.example.com/$i.jpg';
        adapter1.responses[url] = i == 50 ? _secondPng : _firstPng;
        await client1.fetchImage(url);
      }

      expect(adapter1.requestCount, 105);
      expect(client1.getMemoryCacheSize(), 100);
      expect(await client1.getCacheSize(), 105);

      // 再次请求第 0 张图（已被 L1 淘汰），应直接命中 L2 硬盘并回填 L1
      final res0 = await client1.fetchImage('https://img.example.com/0.jpg');
      expect(res0.data, _firstPng);
      expect(adapter1.requestCount, 105);

      // 模拟重启：新建客户端实例（L1 为空），请求第 50 张应直接命中硬盘
      final adapter2 = _FakeHttpClientAdapter();
      final dio2 = Dio()..httpClientAdapter = adapter2;
      final client2 = ImageHttpClient.forTesting(
        dio: dio2,
        diskCache: createTestDiskCache(),
      );

      final res50 = await client2.fetchImage('https://img.example.com/50.jpg');
      expect(res50.data, _secondPng);
      expect(adapter2.requestCount, 0);
      expect(client2.getMemoryCacheSize(), 1);
    });

    test('Cookie 指纹跨实例保持稳定且不同 Cookie 互相隔离', () async {
      const url = 'https://tracker.example.com/cover.jpg';
      final adapter1 = _FakeHttpClientAdapter();
      adapter1.responses[url] = _firstPng;
      final dio1 = Dio()..httpClientAdapter = adapter1;
      final client1 = ImageHttpClient.forTesting(
        dio: dio1,
        diskCache: createTestDiskCache(),
      );

      await client1.fetchImage(
        url,
        siteBaseUrl: 'https://tracker.example.com',
        siteCookie: 'uid=100; pass=abc',
      );
      expect(adapter1.requestCount, 1);

      // 重启后使用相同 Cookie 应命中硬盘缓存
      final adapter2 = _FakeHttpClientAdapter();
      adapter2.responses[url] = _secondPng;
      final dio2 = Dio()..httpClientAdapter = adapter2;
      final client2 = ImageHttpClient.forTesting(
        dio: dio2,
        diskCache: createTestDiskCache(),
      );

      final cached = await client2.fetchImage(
        url,
        siteBaseUrl: 'https://tracker.example.com',
        siteCookie: 'uid=100; pass=abc',
      );
      expect(cached.data, _firstPng);
      expect(adapter2.requestCount, 0);

      // 更换 Cookie 应重新发起网络请求，不串缓存
      final fresh = await client2.fetchImage(
        url,
        siteBaseUrl: 'https://tracker.example.com',
        siteCookie: 'uid=200; pass=xyz',
      );
      expect(fresh.data, _secondPng);
      expect(adapter2.requestCount, 1);
    });

    test('同一缓存键并发请求仅触发一次网络请求', () async {
      const url = 'https://img.example.com/concurrent.jpg';
      final adapter = _FakeHttpClientAdapter();
      adapter.blocker = Completer<void>();
      final dio = Dio()..httpClientAdapter = adapter;
      final client = ImageHttpClient.forTesting(
        dio: dio,
        diskCache: createTestDiskCache(),
      );

      final f1 = client.fetchImage(url);
      final f2 = client.fetchImage(url);
      // 等待请求到达 adapter
      await Future<void>.delayed(const Duration(milliseconds: 10));
      adapter.blocker!.complete();

      final results = await Future.wait([f1, f2]);
      expect(adapter.requestCount, 1);
      expect(results[0].data, _firstPng);
      expect(results[1].data, _firstPng);
    });

    test('网络失败时会清理对应缓存并抛出异常', () async {
      const url = 'https://img.example.com/fail.jpg';
      final adapter = _FakeHttpClientAdapter()..shouldFail = true;
      final dio = Dio()..httpClientAdapter = adapter;
      final client = ImageHttpClient.forTesting(
        dio: dio,
        diskCache: createTestDiskCache(),
      );

      await expectLater(client.fetchImage(url), throwsA(isA<DioException>()));
      expect(client.getMemoryCacheSize(), 0);
      expect(await client.getCacheSize(), 0);
    });

    test('拒绝 HTTP 200 的 HTML 响应，重试能获取正常图片', () async {
      const url = 'https://img.example.com/cover.png';
      final adapter = _FakeHttpClientAdapter()
        ..responses[url] = utf8.encode('<html>Please log in</html>')
        ..responseHeaders = {
          'content-type': ['text/html'],
        };
      final client = createClient(adapter);

      await expectLater(client.fetchImage(url), throwsFormatException);
      expect(client.getMemoryCacheSize(), 0);
      expect(await client.getCacheSize(), 0);

      adapter.responses[url] = _secondPng;
      adapter.responseHeaders = {
        'content-type': ['image/png'],
      };
      expect((await client.fetchImage(url)).data, _secondPng);
      expect(adapter.requestCount, 2);
    });

    test('磁盘图片损坏时删除旧数据并回源', () async {
      const url = 'https://img.example.com/corrupt.png';
      final diskCache = createTestDiskCache();
      await _put(diskCache, '$url||0', _firstPng.take(24).toList());
      final adapter = _FakeHttpClientAdapter()..responses[url] = _secondPng;
      final client = createClient(adapter);

      expect((await client.fetchImage(url)).data, _secondPng);
      expect(adapter.requestCount, 1);
      expect(await client.getCacheSize(), 1);
      expect((await createTestDiskCache().get('$url||0'))?.bytes, _secondPng);
    });

    for (final directive in ['private, no-store', 'no-cache', 'max-age=0']) {
      test('$directive 时同一进程和重启后都重新请求图片', () async {
        const url = 'https://img.example.com/cover.png';
        final adapter = _FakeHttpClientAdapter()
          ..responseHeaders = {
            'cache-control': [directive],
          };
        final client = createClient(adapter);

        expect((await client.fetchImage(url)).data, _firstPng);
        expect(client.getMemoryCacheSize(), 0);
        expect(await client.getCacheSize(), 0);
        await client.fetchImage(url);
        expect(adapter.requestCount, 2);

        final next = _FakeHttpClientAdapter()..responses[url] = _secondPng;
        expect((await createClient(next).fetchImage(url)).data, _secondPng);
        expect(next.requestCount, 1);
      });
    }

    test('max-age 扣除 Age 后的有效期同时用于磁盘和内存', () async {
      const url = 'https://img.example.com/cover.png';
      var now = DateTime.utc(2026, 1, 1);
      final adapter = _FakeHttpClientAdapter()
        ..responseHeaders = {
          'cache-control': ['public, max-age="30"'],
          'age': ['10'],
        };

      await withClock(Clock(() => now), () async {
        await createClient(adapter).fetchImage(url);
        now = now.add(const Duration(seconds: 19));

        final next = _FakeHttpClientAdapter()..responses[url] = _secondPng;
        final client = createClient(next);
        expect((await client.fetchImage(url)).data, _firstPng);
        expect(next.requestCount, 0);

        now = now.add(const Duration(seconds: 1));
        expect((await client.fetchImage(url)).data, _secondPng);
        expect(next.requestCount, 1);
      });
    });

    test('只有 Expires 响应头时按该时间过期', () async {
      const url = 'https://img.example.com/cover.png';
      var now = DateTime.utc(2026, 1, 1);
      final expiry = now.add(const Duration(minutes: 1));
      final adapter = _FakeHttpClientAdapter()
        ..responseHeaders = {
          'expires': [formatHttpDate(expiry)],
        };

      await withClock(Clock(() => now), () async {
        final client = createClient(adapter);
        await client.fetchImage(url);
        await client.fetchImage(url);
        expect(adapter.requestCount, 1);

        now = expiry;
        final next = _FakeHttpClientAdapter()..responses[url] = _secondPng;
        expect((await createClient(next).fetchImage(url)).data, _secondPng);
        expect(next.requestCount, 1);
      });
    });

    test('没有有效期响应头时，重启后只复用七天内的缓存', () async {
      const url = 'https://img.example.com/cover.png';
      var now = DateTime.utc(2026, 1, 1);

      await withClock(Clock(() => now), () async {
        await createClient(_FakeHttpClientAdapter()).fetchImage(url);
        now = now.add(const Duration(days: 7));

        final next = _FakeHttpClientAdapter()..responses[url] = _secondPng;
        expect((await createClient(next).fetchImage(url)).data, _secondPng);
        expect(next.requestCount, 1);
      });
    });
  });
}
