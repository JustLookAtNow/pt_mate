import 'image_disk_cache.dart';

/// Web 等不支持本地文件系统平台的空实现
class _StubImageDiskCache implements ImageDiskCache {
  @override
  Future<void> clear() async {}

  @override
  Future<void> flush() async {}

  @override
  Future<CachedImage?> get(String cacheKey) async => null;

  @override
  Future<int> getCount() async => 0;

  @override
  Future<int> getTotalBytes() async => 0;

  @override
  Future<void> put(
    String cacheKey,
    CachedImage image, {
    required String url,
  }) async {}

  @override
  Future<void> remove(String cacheKey) async {}

  @override
  Future<void> removeByUrlPrefix(String url) async {}
}

/// 创建非 IO 平台的硬盘缓存降级实例
ImageDiskCache createPlatformImageDiskCache({
  required int maxCount,
  required int maxBytes,
  Future<String?> Function()? directoryPathProvider,
  Duration persistDebounce = const Duration(seconds: 2),
}) {
  return _StubImageDiskCache();
}
