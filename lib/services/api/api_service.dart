import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

import '../../models/app_models.dart';
import '../network/timeout_retry.dart';
import '../storage/storage_service.dart';
import 'site_adapter.dart';
import 'api_exceptions.dart';

/// 统一的API服务管理器
/// 负责管理不同站点的适配器实例
class ApiService {
  ApiService._();
  static final ApiService instance = ApiService._();
  static final Logger _logger = Logger();

  final Map<String, SiteAdapter> _adapters = {};
  SiteAdapter? _activeAdapter;

  /// 初始化服务，加载活跃站点的适配器
  Future<void> init() async {
    final swTotal = Stopwatch()..start();
    final activeSite = await StorageService.instance.getActiveSiteConfig();
    if (activeSite?.requiresReauthorization == true) {
      _activeAdapter = null;
      removeAdapter(activeSite!.id);
    } else if (activeSite != null) {
      final swInitAdapter = Stopwatch()..start();
      await _initAdapter(activeSite);
      swInitAdapter.stop();
      if (kDebugMode) {
        _logger.d(
          'ApiService.init: 初始化活跃适配器耗时=${swInitAdapter.elapsedMilliseconds}ms',
        );
      }
    }
    swTotal.stop();
    if (kDebugMode) {
      _logger.d('ApiService.init: 总耗时=${swTotal.elapsedMilliseconds}ms');
    }
  }

  /// 获取当前活跃的适配器
  SiteAdapter? get activeAdapter => _activeAdapter;

  /// 获取指定站点的适配器
  Future<SiteAdapter> getAdapter(SiteConfig siteConfig) async {
    final adapterId = siteConfig.id;
    if (siteConfig.requiresReauthorization) {
      removeAdapter(adapterId);
      throw const SiteAuthenticationException(
        message: SiteConfig.cbgReauthorizationMessage,
      );
    }

    if (_adapters.containsKey(adapterId)) {
      return _adapters[adapterId]!;
    }

    final adapter = await _createAndInitAdapter(
      siteConfig,
      logLabel: 'getAdapter',
    );
    _adapters[adapterId] = adapter;

    return adapter;
  }

  /// 创建一个不进入缓存的临时适配器
  Future<SiteAdapter> createTemporaryAdapter(SiteConfig siteConfig) {
    return _createAndInitAdapter(
      siteConfig,
      logLabel: 'createTemporaryAdapter',
    );
  }

  Future<SiteAdapter> _createAndInitAdapter(
    SiteConfig siteConfig, {
    required String logLabel,
  }) async {
    // 创建新的适配器实例
    final adapter = SiteAdapterFactory.createAdapter(siteConfig);
    final swInit = Stopwatch()..start();
    await adapter.init(siteConfig);
    swInit.stop();
    if (kDebugMode) {
      _logger.d(
        'ApiService.$logLabel: 适配器(${siteConfig.siteType.id})初始化耗时=${swInit.elapsedMilliseconds}ms',
      );
    }
    return adapter;
  }

  /// 设置活跃站点
  Future<void> setActiveSite(SiteConfig siteConfig) async {
    // 清除该站点的缓存适配器，确保使用最新配置
    removeAdapter(siteConfig.id);
    if (siteConfig.requiresReauthorization) {
      _activeAdapter = null;
      return;
    }
    _activeAdapter = await getAdapter(siteConfig);
  }

  /// 移除站点适配器
  void removeAdapter(String siteId) {
    _adapters.remove(siteId);
    if (_activeAdapter?.siteConfig.id == siteId) {
      _activeAdapter = null;
    }
  }

  /// 清除所有适配器
  void clearAdapters() {
    _adapters.clear();
    _activeAdapter = null;
  }

  /// 私有方法：初始化指定站点的适配器
  Future<void> _initAdapter(SiteConfig siteConfig) async {
    try {
      _activeAdapter = await getAdapter(siteConfig);
    } catch (e) {
      // 初始化失败，记录错误但不抛出异常
      // Failed to initialize adapter for site ${siteConfig.name}: $e
    }
  }

  // 便捷方法：直接使用活跃适配器进行操作

  /// 获取用户资料
  Future<MemberProfile> fetchMemberProfile({String? apiKey}) async {
    if (_activeAdapter == null) {
      throw StateError('No active site adapter available');
    }
    return _activeAdapter!.fetchMemberProfile(apiKey: apiKey);
  }

  /// 搜索种子
  Future<TorrentSearchResult> searchTorrents({
    String? keyword,
    int pageNumber = 1,
    int pageSize = 30,
    int? onlyFav,
    Map<String, dynamic>? additionalParams,
  }) async {
    if (_activeAdapter == null) {
      throw StateError('No active site adapter available');
    }
    return _activeAdapter!.searchTorrents(
      keyword: keyword,
      pageNumber: pageNumber,
      pageSize: pageSize,
      onlyFav: onlyFav,
      additionalParams: additionalParams,
    );
  }

  /// 使用指定站点搜索种子（专用于聚合搜索，支持真正的并发）
  Future<TorrentSearchResult> searchTorrentsWithSite({
    required SiteConfig siteConfig,
    String? keyword,
    int pageNumber = 1,
    int pageSize = 30,
    int? onlyFav,
    Map<String, dynamic>? additionalParams,
  }) async {
    final adapter = await getAdapter(siteConfig);
    return adapter.searchTorrents(
      keyword: keyword,
      pageNumber: pageNumber,
      pageSize: pageSize,
      onlyFav: onlyFav,
      additionalParams: additionalParams,
    );
  }

  /// 获取种子详情
  Future<TorrentDetail> fetchTorrentDetail(
    String id, {
    SiteConfig? siteConfig,
    String? description,
    String? detailUrl,
  }) async {
    // 如果提供了siteConfig，使用临时适配器
    if (siteConfig != null) {
      final adapter = await getAdapter(siteConfig);
      return adapter.fetchTorrentDetail(
        id,
        description: description,
        detailUrl: detailUrl,
      );
    }

    // 否则使用当前活跃适配器
    if (_activeAdapter == null) {
      throw StateError('No active site adapter available');
    }
    return _activeAdapter!.fetchTorrentDetail(
      id,
      description: description,
      detailUrl: detailUrl,
    );
  }

  /// 获取种子评论列表
  Future<TorrentCommentList> fetchComments(
    String id, {
    int pageNumber = 1,
    int pageSize = 20,
    SiteConfig? siteConfig,
  }) async {
    // 如果提供了siteConfig，使用临时适配器
    if (siteConfig != null) {
      final adapter = await getAdapter(siteConfig);
      return adapter.fetchComments(
        id,
        pageNumber: pageNumber,
        pageSize: pageSize,
      );
    }

    // 否则使用当前活跃适配器
    if (_activeAdapter == null) {
      throw StateError('No active site adapter available');
    }
    return _activeAdapter!.fetchComments(
      id,
      pageNumber: pageNumber,
      pageSize: pageSize,
    );
  }

  /// 生成下载令牌
  Future<String> genDlToken({
    required String id,
    String? url,
    SiteConfig? siteConfig,
  }) async {
    if (siteConfig?.requiresReauthorization == true) {
      throw const SiteAuthenticationException(
        message: SiteConfig.cbgReauthorizationMessage,
      );
    }
    final targetType = (siteConfig ?? _activeAdapter?.siteConfig)?.siteType;
    if (targetType != SiteType.piggo &&
        url != null &&
        url.isNotEmpty &&
        !url.contains('{jwt}')) {
      return url;
    }

    // 如果提供了siteConfig，使用临时适配器
    if (siteConfig != null) {
      final adapter = await getAdapter(siteConfig);
      return retryOnTimeout(() => adapter.genDlToken(id: id, url: url));
    }

    // 否则使用当前活跃适配器
    if (_activeAdapter == null) {
      throw StateError('No active site adapter available');
    }
    return retryOnTimeout(() => _activeAdapter!.genDlToken(id: id, url: url));
  }

  /// 查询下载历史
  Future<Map<String, dynamic>> queryHistory({
    required List<String> tids,
  }) async {
    if (_activeAdapter == null) {
      throw StateError('No active site adapter available');
    }
    return _activeAdapter!.queryHistory(tids: tids);
  }

  /// 切换种子收藏状态
  /// 指定 [siteConfig] 时使用种子来源站点，否则使用当前活跃站点。
  Future<void> toggleCollection({
    required String id,
    required bool make,
    SiteConfig? siteConfig,
  }) async {
    final adapter = siteConfig != null
        ? await getAdapter(siteConfig)
        : _activeAdapter;
    if (adapter == null) {
      throw StateError('No active site adapter available');
    }
    return retryOnTimeout(
      () => adapter.toggleCollection(torrentId: id, make: make),
    );
  }

  /// 测试连接
  Future<bool> testConnection() async {
    if (_activeAdapter == null) {
      return false;
    }
    return _activeAdapter!.testConnection();
  }

  /// 使用指定站点配置测试连接
  Future<bool> testConnectionWithSite(SiteConfig siteConfig) async {
    try {
      final adapter = await getAdapter(siteConfig);
      return await adapter.testConnection();
    } catch (e) {
      return false;
    }
  }
}
