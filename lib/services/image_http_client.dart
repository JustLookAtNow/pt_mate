import 'dart:collection';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:http_parser/http_parser.dart';

import 'image_disk_cache.dart';

class ImageHttpClient {
  ImageHttpClient._({Dio? dio, ImageDiskCache? diskCache})
    : _dio = dio ?? _createDefaultDio(),
      _diskCache =
          diskCache ??
          createImageDiskCache(
            maxCount: _maxDiskCacheSize,
            maxBytes: _maxDiskCacheSizeBytes,
          );

  @visibleForTesting
  factory ImageHttpClient.forTesting({Dio? dio, ImageDiskCache? diskCache}) {
    return ImageHttpClient._(dio: dio, diskCache: diskCache);
  }

  static final ImageHttpClient instance = ImageHttpClient._();

  // L1 内存热缓存配置
  static const int _maxMemoryCacheSize = 100; // 最大内存缓存图片数量
  static const int _maxMemoryCacheSizeBytes = 50 * 1024 * 1024; // 最大内存缓存大小 50MB

  // L2 硬盘持久化缓存配置
  static const int _maxDiskCacheSize = 1000; // 最大硬盘缓存图片数量
  static const int _maxDiskCacheSizeBytes = 500 * 1024 * 1024; // 最大硬盘缓存大小 500MB
  static const Duration _maxCacheAge = Duration(days: 7);

  static Dio _createDefaultDio() {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36',
          'Accept': 'image/webp,image/apng,image/*,*/*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
          'Cache-Control': 'no-cache',
          'Pragma': 'no-cache',
        },
      ),
    );
  }

  final Dio _dio;
  final ImageDiskCache _diskCache;

  // L1 内存缓存（按 LRU 访问顺序排列，尾部为最近使用）
  final LinkedHashMap<String, CachedImage> _memoryCache = LinkedHashMap();
  int _memoryCacheBytes = 0;

  // 正在请求的 Future 缓存，避免同 key 并发重复读取硬盘或发起网络请求
  final Map<String, Future<Response<List<int>>>> _pendingRequests = {};

  /// 获取图片数据（L1 内存 -> L2 硬盘 -> 网络）
  Future<Response<List<int>>> fetchImage(
    String url, {
    String? siteBaseUrl,
    String? siteCookie,
  }) async {
    final cacheKey = _buildCacheKey(
      url,
      siteBaseUrl: siteBaseUrl,
      siteCookie: siteCookie,
    );

    // 1. 优先命中 L1 内存热缓存
    final memoryImage = _memoryCache[cacheKey];
    if (memoryImage != null) {
      if (memoryImage.expiresAt.isAfter(clock.now())) {
        _touchMemoryCache(cacheKey);
        return Response<List<int>>(
          data: memoryImage.bytes,
          statusCode: 200,
          requestOptions: RequestOptions(path: url),
        );
      }
      _removeFromMemoryCache(cacheKey);
    }

    // 2. 如果已有同 key 在加载中（读盘或网络），复用同一个 Future
    final pending = _pendingRequests[cacheKey];
    if (pending != null) {
      return pending;
    }

    // 3. 查询 L2 硬盘缓存，未命中则回源网络
    final future = _fetchFromDiskOrNetwork(
      cacheKey,
      url,
      siteBaseUrl: siteBaseUrl,
      siteCookie: siteCookie,
    );
    _pendingRequests[cacheKey] = future;

    try {
      return await future;
    } finally {
      _pendingRequests.remove(cacheKey);
    }
  }

  Future<Response<List<int>>> _fetchFromDiskOrNetwork(
    String cacheKey,
    String url, {
    String? siteBaseUrl,
    String? siteCookie,
  }) async {
    final diskImage = await _diskCache.get(cacheKey);
    if (diskImage != null) {
      if (await _canDecodeImage(diskImage.bytes) &&
          diskImage.expiresAt.isAfter(clock.now())) {
        _addToMemoryCache(cacheKey, diskImage);
        return Response<List<int>>(
          data: diskImage.bytes,
          statusCode: 200,
          requestOptions: RequestOptions(path: url),
        );
      }
      await _diskCache.remove(cacheKey);
    }

    final response = await _fetchImageFromNetwork(
      url,
      siteBaseUrl: siteBaseUrl,
      siteCookie: siteCookie,
    );
    if (response.statusCode != 200) return response;

    final expiresAt = _cacheExpiry(response.headers);
    final data = response.data;
    final bytes = data is Uint8List
        ? data
        : Uint8List.fromList(data ?? const []);
    if (!await _canDecodeImage(bytes)) {
      throw const FormatException('响应内容无法解码为图片');
    }
    if (expiresAt != null && expiresAt.isAfter(clock.now())) {
      final image = CachedImage(bytes, expiresAt);
      _addToMemoryCache(cacheKey, image);
      await _diskCache.put(cacheKey, image, url: url);
    }
    return response;
  }

  Future<bool> _canDecodeImage(Uint8List bytes) async {
    if (bytes.isEmpty) return false;

    try {
      // 读取缩小后的首帧，识别图片格式正确但像素数据损坏的响应。
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 1,
        targetHeight: 1,
      );
      try {
        final frame = await codec.getNextFrame();
        frame.image.dispose();
        return true;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return false;
    }
  }

  DateTime? _cacheExpiry(Headers headers) {
    final now = clock.now();
    final latestExpiry = now.add(_maxCacheAge);
    int? maxAge;

    for (final value in headers['cache-control'] ?? const <String>[]) {
      for (final directive in value.split(',')) {
        final parts = directive.trim().toLowerCase().split('=');
        final name = parts.first.trim();
        if (name == 'no-store' || name == 'no-cache') return null;
        if (name == 'max-age' && parts.length == 2) {
          final seconds = int.tryParse(parts.last.trim().replaceAll('"', ''));
          if (seconds == null || seconds <= 0) return null;
          if (maxAge == null || seconds < maxAge) maxAge = seconds;
        }
      }
    }

    if (maxAge != null) {
      final age = int.tryParse(headers['age']?.firstOrNull ?? '') ?? 0;
      final remaining = maxAge - (age > 0 ? age : 0);
      if (remaining <= 0) return null;
      if (remaining >= _maxCacheAge.inSeconds) return latestExpiry;
      return now.add(Duration(seconds: remaining));
    }

    final expires = headers['expires']?.firstOrNull;
    if (expires != null) {
      try {
        final expiry = parseHttpDate(expires);
        return expiry.isBefore(latestExpiry) ? expiry : latestExpiry;
      } on FormatException {
        return null;
      }
    }
    return latestExpiry;
  }

  /// 从网络获取图片数据
  Future<Response<List<int>>> _fetchImageFromNetwork(
    String url, {
    String? siteBaseUrl,
    String? siteCookie,
  }) async {
    final shouldAttachCookie = _shouldAttachSiteCookie(
      url,
      siteBaseUrl: siteBaseUrl,
    );

    // 根据不同的图片域名设置不同的 Referer
    String? referer;
    if (siteBaseUrl != null && siteBaseUrl.trim().isNotEmpty) {
      referer = _normalizeBaseUrl(siteBaseUrl);
    } else if (url.contains('doubanio.com')) {
      referer = 'https://www.douban.com/';
    } else if (url.contains('m-team.cc')) {
      referer = 'https://kp.m-team.cc/';
    } else {
      // 从 URL 中提取主域名作为 referer
      final uri = Uri.parse(url);
      referer = '${uri.scheme}://${uri.host}/';
    }

    return await _dio.get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {
          'Referer': referer,
          if (shouldAttachCookie &&
              siteCookie != null &&
              siteCookie.trim().isNotEmpty)
            'Cookie': siteCookie,
        },
      ),
    );
  }

  String _buildCacheKey(String url, {String? siteBaseUrl, String? siteCookie}) {
    final shouldAttachCookie = _shouldAttachSiteCookie(
      url,
      siteBaseUrl: siteBaseUrl,
    );
    final normalizedBaseUrl = _normalizeBaseUrl(siteBaseUrl);
    final cookieFingerprint =
        shouldAttachCookie && siteCookie != null && siteCookie.trim().isNotEmpty
        ? sha256.convert(utf8.encode(siteCookie)).toString().substring(0, 16)
        : '0';
    return '$url|$normalizedBaseUrl|$cookieFingerprint';
  }

  String _normalizeBaseUrl(String? baseUrl) {
    final normalized = baseUrl?.trim() ?? '';
    if (normalized.isEmpty) {
      return '';
    }
    return normalized.endsWith('/') ? normalized : '$normalized/';
  }

  bool _shouldAttachSiteCookie(String url, {String? siteBaseUrl}) {
    final normalizedBaseUrl = _normalizeBaseUrl(siteBaseUrl);
    if (normalizedBaseUrl.isEmpty) {
      return false;
    }

    try {
      final imageUri = Uri.parse(url);
      final siteUri = Uri.parse(normalizedBaseUrl);
      final imageHost = imageUri.host.toLowerCase();
      final siteHost = siteUri.host.toLowerCase();

      if (imageHost.isEmpty || siteHost.isEmpty) {
        return false;
      }

      if (imageHost == siteHost) {
        return true;
      }

      if (imageHost.endsWith('.$siteHost') ||
          siteHost.endsWith('.$imageHost')) {
        return true;
      }

      final imageRootDomain = _rootDomain(imageHost);
      final siteRootDomain = _rootDomain(siteHost);
      return imageRootDomain.isNotEmpty && imageRootDomain == siteRootDomain;
    } catch (_) {
      return false;
    }
  }

  String _rootDomain(String host) {
    final segments = host.split('.');
    if (segments.length < 2) {
      return host;
    }
    return '${segments[segments.length - 2]}.${segments.last}';
  }

  /// 更新 L1 内存缓存访问顺序（LRU）
  void _touchMemoryCache(String cacheKey) {
    final data = _memoryCache.remove(cacheKey);
    if (data != null) {
      _memoryCache[cacheKey] = data;
    }
  }

  /// 添加到 L1 内存缓存，超限时按 LRU 淘汰
  void _addToMemoryCache(String cacheKey, CachedImage image) {
    final size = image.bytes.length;
    // 若单张图片已超过 L1 总上限，跳过 L1 仅保留在 L2 硬盘缓存
    if (size > _maxMemoryCacheSizeBytes) {
      _removeFromMemoryCache(cacheKey);
      return;
    }

    _removeFromMemoryCache(cacheKey);
    while (_memoryCache.isNotEmpty &&
        (_memoryCache.length >= _maxMemoryCacheSize ||
            _memoryCacheBytes + size > _maxMemoryCacheSizeBytes)) {
      final oldestKey = _memoryCache.keys.first;
      _removeFromMemoryCache(oldestKey);
    }

    _memoryCache[cacheKey] = image;
    _memoryCacheBytes += size;
  }

  /// 从 L1 内存缓存移除
  void _removeFromMemoryCache(String cacheKey) {
    final removed = _memoryCache.remove(cacheKey);
    if (removed != null) {
      _memoryCacheBytes -= removed.bytes.length;
      if (_memoryCacheBytes < 0) _memoryCacheBytes = 0;
    }
  }

  /// 清理全部图片缓存（含内存与硬盘）
  Future<void> clearCache() async {
    _memoryCache.clear();
    _memoryCacheBytes = 0;
    await _diskCache.clear();
  }

  /// 获取硬盘缓存中的图片数量
  Future<int> getCacheSize() {
    return _diskCache.getCount();
  }

  /// 获取硬盘缓存占用的字节数
  Future<int> getCacheSizeBytes() {
    return _diskCache.getTotalBytes();
  }

  /// 获取 L1 内存缓存中的图片数量
  int getMemoryCacheSize() {
    return _memoryCache.length;
  }

  /// 获取 L1 内存缓存占用的字节数
  int getMemoryCacheSizeBytes() {
    return _memoryCacheBytes;
  }

  /// 移除特定 URL 关联的内存与硬盘缓存
  Future<void> removeCacheForUrl(String url) async {
    final keys = _memoryCache.keys
        .where((key) => key.startsWith('$url|'))
        .toList();
    for (final key in keys) {
      _removeFromMemoryCache(key);
    }
    await _diskCache.removeByUrlPrefix(url);
  }
}
