import 'dart:typed_data';

import 'image_disk_cache_stub.dart'
    if (dart.library.io) 'image_disk_cache_io.dart';

class CachedImage {
  const CachedImage(this.bytes, this.expiresAt);

  final Uint8List bytes;
  final DateTime expiresAt;
}

/// 图片硬盘缓存抽象接口
abstract class ImageDiskCache {
  /// 根据缓存键读取未过期的图片，未命中返回 null
  Future<CachedImage?> get(String cacheKey);

  /// 写入图片字节到硬盘缓存，并在超出限制时按 LRU 淘汰
  Future<void> put(String cacheKey, CachedImage image, {required String url});

  /// 移除指定缓存键对应的缓存
  Future<void> remove(String cacheKey);

  /// 移除指定 URL 前缀关联的所有缓存
  Future<void> removeByUrlPrefix(String url);

  /// 清空所有硬盘缓存
  Future<void> clear();

  /// 获取当前硬盘缓存的图片数量
  Future<int> getCount();

  /// 获取当前硬盘缓存占用的总字节数
  Future<int> getTotalBytes();

  /// 立即把内存索引刷入磁盘（主要用于测试或生命周期收尾）
  Future<void> flush();
}

/// 创建平台适配的图片硬盘缓存实例
ImageDiskCache createImageDiskCache({
  required int maxCount,
  required int maxBytes,
  Future<String?> Function()? directoryPathProvider,
  Duration persistDebounce = const Duration(seconds: 2),
}) {
  return createPlatformImageDiskCache(
    maxCount: maxCount,
    maxBytes: maxBytes,
    directoryPathProvider: directoryPathProvider,
    persistDebounce: persistDebounce,
  );
}
