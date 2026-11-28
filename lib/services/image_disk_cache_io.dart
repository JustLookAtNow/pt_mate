import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'image_disk_cache.dart';

/// 创建 IO 平台的硬盘缓存实例
ImageDiskCache createPlatformImageDiskCache({
  required int maxCount,
  required int maxBytes,
  Future<String?> Function()? directoryPathProvider,
  Duration persistDebounce = const Duration(seconds: 2),
}) {
  return IoImageDiskCache(
    maxCount: maxCount,
    maxBytes: maxBytes,
    directoryPathProvider: directoryPathProvider,
    persistDebounce: persistDebounce,
  );
}

class _DiskCacheEntry {
  final File file;
  final String urlId;
  final int sizeBytes;
  final DateTime expiresAt;

  _DiskCacheEntry({
    required this.file,
    required this.urlId,
    required this.sizeBytes,
    required this.expiresAt,
  });
}

/// 基于本地文件系统与轻量 JSON 索引的图片硬盘缓存（LRU 淘汰）
class IoImageDiskCache implements ImageDiskCache {
  static const String _subDirName = 'image_cache';
  static const String _indexFileName = 'index.json';
  static const String _cacheFileExt = '.cache';
  static const String _tempFileExt = '.tmp';
  static const int _indexVersion = 2;
  // 文件名保存恢复所需的元数据，索引只记录 LRU 顺序。
  static final _cacheFileName = RegExp(
    r'^([a-f0-9]{64})\.([a-f0-9]{64})\.([0-9]+)\.cache$',
  );

  final int maxCount;
  final int maxBytes;
  final Future<String?> Function()? directoryPathProvider;
  final Duration persistDebounce;

  // 按访问顺序维护的 LRU 映射：头部是最久未访问项，尾部是最近访问项
  final LinkedHashMap<String, _DiskCacheEntry> _entries =
      LinkedHashMap<String, _DiskCacheEntry>();
  int _totalBytes = 0;

  Directory? _cacheDir;
  bool _disabled = false;
  Future<void>? _initFuture;
  Future<void> _mutationChain = Future<void>.value();
  Timer? _persistTimer;
  bool _indexDirty = false;

  IoImageDiskCache({
    required this.maxCount,
    required this.maxBytes,
    this.directoryPathProvider,
    this.persistDebounce = const Duration(seconds: 2),
  });

  @override
  Future<CachedImage?> get(String cacheKey) async {
    await _ensureInitialized();
    if (_disabled) return null;

    final fileId = _hashKey(cacheKey);
    final entry = _entries[fileId];
    if (entry == null) return null;
    if (!entry.expiresAt.isAfter(clock.now())) {
      await remove(cacheKey);
      return null;
    }

    try {
      final bytes = await entry.file.readAsBytes();
      if (bytes.isEmpty) {
        await remove(cacheKey);
        return null;
      }

      // 命中后将访问顺序移至尾部。
      await _enqueueMutation(() async {
        final current = _entries.remove(fileId);
        if (current != null) {
          _entries[fileId] = current;
          await _markIndexDirty();
        }
      });
      return CachedImage(bytes, entry.expiresAt);
    } catch (_) {
      await remove(cacheKey);
      return null;
    }
  }

  @override
  Future<void> put(
    String cacheKey,
    CachedImage image, {
    required String url,
  }) async {
    await _ensureInitialized();
    if (_disabled) return;

    final fileId = _hashKey(cacheKey);
    final data = image.bytes;
    final expiresAtMs = image.expiresAt.millisecondsSinceEpoch;
    if (data.isEmpty ||
        data.length > maxBytes ||
        maxCount <= 0 ||
        expiresAtMs <= clock.now().millisecondsSinceEpoch) {
      await remove(cacheKey);
      return;
    }

    final urlId = _hashKey(url);
    await _enqueueMutation(() async {
      try {
        await _deleteEntry(fileId);
        await _evictToFit(incomingBytes: data.length);

        final targetFile = File(
          '${_cacheDir!.path}${Platform.pathSeparator}'
          '$fileId.$urlId.$expiresAtMs$_cacheFileExt',
        );
        await _writeFileAtomically(targetFile, data);

        _entries[fileId] = _DiskCacheEntry(
          file: targetFile,
          urlId: urlId,
          sizeBytes: data.length,
          expiresAt: DateTime.fromMillisecondsSinceEpoch(expiresAtMs),
        );
        _totalBytes += data.length;
        await _markIndexDirty();
      } catch (_) {
        // 硬盘写入失败不影响正常返回图片，清理可能残留的索引项
        await _deleteEntry(fileId);
      }
    });
  }

  @override
  Future<void> remove(String cacheKey) async {
    await _ensureInitialized();
    if (_disabled) return;

    final fileId = _hashKey(cacheKey);
    await _enqueueMutation(() async {
      if (await _deleteEntry(fileId)) {
        await _markIndexDirty();
      }
    });
  }

  @override
  Future<void> removeByUrlPrefix(String url) async {
    await _ensureInitialized();
    if (_disabled) return;

    final urlId = _hashKey(url);
    await _enqueueMutation(() async {
      final matchedIds = _entries.entries
          .where((e) => e.value.urlId == urlId)
          .map((e) => e.key)
          .toList();
      for (final fileId in matchedIds) {
        await _deleteEntry(fileId);
      }
      if (matchedIds.isNotEmpty) {
        await _markIndexDirty();
      }
    });
  }

  @override
  Future<void> clear() async {
    await _ensureInitialized();
    if (_disabled) return;

    await _enqueueMutation(() async {
      _persistTimer?.cancel();
      _persistTimer = null;
      _indexDirty = false;
      _entries.clear();
      _totalBytes = 0;

      final dir = _cacheDir;
      if (dir != null && await dir.exists()) {
        await for (final entity in dir.list()) {
          if (entity is File) {
            await _safeDeleteFile(entity);
          }
        }
      }
    });
  }

  @override
  Future<int> getCount() async {
    await _ensureInitialized();
    return _entries.length;
  }

  @override
  Future<int> getTotalBytes() async {
    await _ensureInitialized();
    return _totalBytes;
  }

  @override
  Future<void> flush() async {
    await _ensureInitialized();
    if (_disabled) return;
    await _enqueueMutation(() async {
      _persistTimer?.cancel();
      _persistTimer = null;
      if (_indexDirty) {
        await _writeIndexNow();
      }
    });
  }

  Future<void> _ensureInitialized() {
    return _initFuture ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
      final basePath = await _resolveBasePath();
      if (basePath == null || basePath.trim().isEmpty) {
        _disabled = true;
        return;
      }

      final dir = Directory('$basePath${Platform.pathSeparator}$_subDirName');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;

      await _loadAndReconcileIndex(dir);
    } catch (_) {
      // 无法访问本地缓存目录时（如无平台通道的测试环境）自动降级，不影响应用运行
      _disabled = true;
    }
  }

  Future<String?> _resolveBasePath() async {
    if (directoryPathProvider != null) {
      return await directoryPathProvider!();
    }
    try {
      final cacheDir = await getApplicationCacheDirectory();
      return cacheDir.path;
    } catch (_) {
      try {
        final tempDir = await getTemporaryDirectory();
        return tempDir.path;
      } catch (_) {
        return null;
      }
    }
  }

  /// 读取持久化索引并与磁盘文件对账，清理残留临时文件并纳入孤儿缓存文件
  Future<void> _loadAndReconcileIndex(Directory dir) async {
    final diskEntries = <String, _DiskCacheEntry>{};
    final diskModified = <String, DateTime>{};
    final now = clock.now();

    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final name = _basename(entity.path);
      if (name.endsWith(_tempFileExt)) {
        await _safeDeleteFile(entity);
        continue;
      }
      if (!name.endsWith(_cacheFileExt)) continue;

      final match = _cacheFileName.firstMatch(name);
      if (match == null) {
        // 旧格式的文件无法恢复 URL 和过期时间。
        await _safeDeleteFile(entity);
        continue;
      }

      try {
        final fileId = match[1]!;
        final expiresAt = DateTime.fromMillisecondsSinceEpoch(
          int.parse(match[3]!),
        );
        if (!expiresAt.isAfter(now)) {
          await _safeDeleteFile(entity);
          continue;
        }
        final stat = await entity.stat();
        if (stat.size <= 0) {
          await _safeDeleteFile(entity);
          continue;
        }
        diskEntries[fileId] = _DiskCacheEntry(
          file: entity,
          urlId: match[2]!,
          sizeBytes: stat.size,
          expiresAt: expiresAt,
        );
        diskModified[fileId] = stat.modified;
      } catch (_) {
        await _safeDeleteFile(entity);
      }
    }

    final indexedIds = <String>[];
    var hasValidIndex = false;
    final indexFile = _indexFile();
    if (await indexFile.exists()) {
      try {
        final raw = await indexFile.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic> &&
            decoded['version'] == _indexVersion &&
            decoded['entries'] is List) {
          hasValidIndex = true;
          indexedIds.addAll((decoded['entries'] as List).whereType<String>());
        }
      } catch (_) {
        // 索引损坏时忽略旧索引，交由下方孤儿文件扫描重建
      }
    }

    for (final fileId in indexedIds) {
      final entry = diskEntries.remove(fileId);
      if (entry == null) continue;
      _entries[fileId] = entry;
      _totalBytes += entry.sizeBytes;
    }

    // 纳入磁盘上存在但索引中缺失的缓存文件（按修改时间从旧到新排列）
    final orphans = diskEntries.keys.toList()
      ..sort((a, b) => diskModified[a]!.compareTo(diskModified[b]!));
    for (final fileId in orphans) {
      final entry = diskEntries[fileId]!;
      _entries[fileId] = entry;
      _totalBytes += entry.sizeBytes;
    }

    await _evictToFit(incomingBytes: 0);
    if (!hasValidIndex ||
        orphans.isNotEmpty ||
        indexedIds.length != _entries.length) {
      await _writeIndexNow();
    }
  }

  /// 按 LRU 顺序淘汰最久未访问的文件，直到满足数量与字节数上限
  Future<void> _evictToFit({required int incomingBytes}) async {
    final maxAllowedCount = incomingBytes > 0 ? maxCount - 1 : maxCount;
    while (_entries.isNotEmpty &&
        (_entries.length > maxAllowedCount ||
            _totalBytes + incomingBytes > maxBytes)) {
      final oldestId = _entries.keys.first;
      await _deleteEntry(oldestId);
    }
  }

  Future<bool> _deleteEntry(String fileId) async {
    final removed = _entries.remove(fileId);
    if (removed != null) {
      _totalBytes -= removed.sizeBytes;
      if (_totalBytes < 0) _totalBytes = 0;
      _indexDirty = true;
      await _safeDeleteFile(removed.file);
      return true;
    }
    return false;
  }

  Future<void> _markIndexDirty() async {
    _indexDirty = true;
    if (persistDebounce <= Duration.zero) {
      await _writeIndexNow();
      return;
    }
    _scheduleIndexPersist();
  }

  void _scheduleIndexPersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(persistDebounce, () {
      unawaited(
        _enqueueMutation(() async {
          if (_indexDirty) {
            await _writeIndexNow();
          }
        }),
      );
    });
  }

  Future<void> _writeIndexNow() async {
    if (_cacheDir == null || _disabled) return;
    _indexDirty = false;
    final payload = jsonEncode({
      'version': _indexVersion,
      'entries': _entries.keys.toList(growable: false),
    });
    await _writeFileAtomically(_indexFile(), utf8.encode(payload));
  }

  Future<void> _writeFileAtomically(File target, List<int> bytes) async {
    final tempFile = File('${target.path}$_tempFileExt');
    await tempFile.writeAsBytes(bytes, flush: true);
    if (await target.exists()) {
      await _safeDeleteFile(target);
    }
    await tempFile.rename(target.path);
  }

  Future<void> _enqueueMutation(Future<void> Function() action) {
    final next = _mutationChain.then((_) => action());
    _mutationChain = next.catchError((_) {});
    return next;
  }

  Future<void> _safeDeleteFile(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  File _indexFile() {
    return File('${_cacheDir!.path}${Platform.pathSeparator}$_indexFileName');
  }

  String _hashKey(String cacheKey) {
    return sha256.convert(utf8.encode(cacheKey)).toString();
  }

  String _basename(String path) {
    final sepIndex = path.lastIndexOf(Platform.pathSeparator);
    return sepIndex >= 0 ? path.substring(sepIndex + 1) : path;
  }
}
