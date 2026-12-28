import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

import '../../models/app_models.dart';
import '../network/network_timeout_settings.dart';
import '../site_config_service.dart';
import 'site_adapter.dart';
import 'api_exceptions.dart';
import '../../utils/format.dart';

/// M-Team站点适配器实现
class MTeamAdapter extends SiteAdapter {
  late SiteConfig _siteConfig;
  late Dio _dio;
  bool _isCbgApi = false;
  Map<String, String>? _discountMapping;
  Map<String, String>? _tagMapping;
  static final Logger _logger = Logger();

  @override
  SiteConfig get siteConfig => _siteConfig;

  @visibleForTesting
  void setHttpClientAdapterForTesting(HttpClientAdapter adapter) {
    _dio.httpClientAdapter = adapter;
  }

  @override
  Future<void> init(SiteConfig config) async {
    if (config.requiresReauthorization) {
      throw const SiteAuthenticationException(
        message: SiteConfig.cbgReauthorizationMessage,
      );
    }
    final swTotal = Stopwatch()..start();
    _siteConfig = config;
    final base = Uri.tryParse(config.baseUrl.trim());
    final cbgBase = Uri.parse(SiteConfig.cbgApiUrl);
    // Only the official CBG API uses the CBG-specific compatibility behavior.
    _isCbgApi =
        base != null &&
        base.scheme == cbgBase.scheme &&
        base.host == cbgBase.host &&
        base.port == cbgBase.port &&
        base.userInfo.isEmpty &&
        (base.path.isEmpty || base.path == '/') &&
        !base.hasQuery &&
        !base.hasFragment;

    // 加载优惠类型映射配置
    final swDiscount = Stopwatch()..start();
    await _loadDiscountMapping();
    swDiscount.stop();
    // 加载标签映射配置
    await _loadTagMapping();
    if (kDebugMode) {
      _logger.d(
        'MTeamAdapter.init: 加载优惠映射耗时=${swDiscount.elapsedMilliseconds}ms',
      );
    }

    _dio = NetworkTimeoutSettings.instance.createDio();

    final swInterceptors = Stopwatch()..start();
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          // 设置baseUrl
          if (options.baseUrl.isEmpty || options.baseUrl == '/') {
            var base = _siteConfig.baseUrl.trim();
            if (base.endsWith('/')) base = base.substring(0, base.length - 1);
            options.baseUrl = base;
          }

          // 动态设置API密钥和UA
          options.headers['accept'] = 'application/json, text/plain, */*';
          options.headers['user-agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36';
          final hasExplicitKey =
              options.headers.containsKey('x-api-key') &&
              ((options.headers['x-api-key']?.toString().isNotEmpty) == true);
          final siteKey = _siteConfig.apiKey ?? '';
          if (!hasExplicitKey && siteKey.isNotEmpty) {
            options.headers['x-api-key'] = siteKey;
          }

          return handler.next(options);
        },
      ),
    );
    swInterceptors.stop();
    if (kDebugMode) {
      _logger.d(
        'MTeamAdapter.init: 配置Dio与拦截器耗时=${swInterceptors.elapsedMilliseconds}ms',
      );
    }
    swTotal.stop();
    if (kDebugMode) {
      _logger.d('MTeamAdapter.init: 总耗时=${swTotal.elapsedMilliseconds}ms');
    }
  }

  /// 加载优惠类型映射配置
  Future<void> _loadDiscountMapping() async {
    try {
      final template = await SiteConfigService.getTemplateById(
        '',
        SiteType.mteam,
      );
      if (template?.discountMapping != null) {
        _discountMapping = Map<String, String>.from(template!.discountMapping);
      }
      final specialMapping = await SiteConfigService.getDiscountMapping(
        _siteConfig.baseUrl,
      );
      if (specialMapping.isNotEmpty) {
        _discountMapping?.addAll(specialMapping);
      }
    } catch (e) {
      _discountMapping = {};
    }
  }

  /// 加载标签映射配置
  Future<void> _loadTagMapping() async {
    try {
      final template = await SiteConfigService.getTemplateById(
        '',
        SiteType.mteam,
      );
      if (template?.tagMapping != null) {
        _tagMapping = Map<String, String>.from(template!.tagMapping);
      }
    } catch (e) {
      _tagMapping = {};
    }
  }

  /// 从字符串解析标签类型
  TagType? _parseTagType(String? str) {
    if (str == null || str.isEmpty) return null;

    final mapping = _tagMapping ?? {};
    final enumName = mapping[str];

    if (enumName != null) {
      for (final type in TagType.values) {
        if (type.name.toLowerCase() == enumName.toLowerCase()) {
          return type;
        }
        if (type.content == enumName) {
          return type;
        }
      }
    }
    return null;
  }

  /// 从字符串解析优惠类型
  DiscountType _parseDiscountType(String? str) {
    if (str == null || str.isEmpty) return DiscountType.normal;

    final mapping = _discountMapping ?? {};
    final enumValue = mapping[str];

    if (enumValue != null) {
      for (final type in DiscountType.values) {
        if (type.value == enumValue) {
          return type;
        }
      }
    }

    return DiscountType.normal;
  }

  @override
  Future<MemberProfile> fetchMemberProfile({String? apiKey}) async {
    try {
      final resp = await _dio.post('/api/member/profile');

      final data = resp.data as Map<String, dynamic>;
      if (data['code']?.toString() != '0') {
        throw SiteApiException(
          message: '获取用户资料失败: ${data['message'] ?? '未知错误'}',
          responseData: data,
        );
      }
      // 先解析基础资料
      final baseProfile = _parseMemberProfile(
        data['data'] as Map<String, dynamic>,
      );

      // 追加获取时魔（每小时魔力增长）与做种体积（字节）
      double? bonusPerHour;
      int? seedingSizeBytes;

      try {
        final bonusResp = await _dio.post('/api/tracker/mybonus');
        final bonusData = bonusResp.data as Map<String, dynamic>;
        if (bonusData['code']?.toString() == '0') {
          final formulaParams =
              (bonusData['data'] as Map<String, dynamic>?)?['formulaParams']
                  as Map<String, dynamic>?;
          final finalBs = formulaParams?['finalBs'];
          if (finalBs != null) {
            bonusPerHour = double.tryParse(finalBs.toString());
          }
        }
      } catch (_) {
        // 忽略错误，保持为null
      }

      try {
        final seedResp = await _dio.post('/api/tracker/myPeerStatistics');
        final seedData = seedResp.data as Map<String, dynamic>;
        if (seedData['code']?.toString() == '0') {
          final seederSize =
              (seedData['data'] as Map<String, dynamic>?)?['seederSize'];
          if (seederSize != null) {
            seedingSizeBytes = FormatUtil.parseInt(seederSize.toString());
          }
        }
      } catch (_) {
        // 忽略错误，保持为null
      }

      return MemberProfile(
        username: baseProfile.username,
        bonus: baseProfile.bonus,
        shareRate: baseProfile.shareRate,
        uploadedBytes: baseProfile.uploadedBytes,
        downloadedBytes: baseProfile.downloadedBytes,
        uploadedBytesString: baseProfile.uploadedBytesString,
        downloadedBytesString: baseProfile.downloadedBytesString,
        userId: baseProfile.userId,
        passKey: baseProfile.passKey,
        lastAccess: baseProfile.lastAccess,
        bonusPerHour: bonusPerHour,
        seedingSizeBytes: seedingSizeBytes,
      );
    } catch (e) {
      throw ApiExceptionAdapter.wrapError(e, '获取用户资料');
    }
  }

  /// 解析 M-Team 站点的用户资料数据
  MemberProfile _parseMemberProfile(Map<String, dynamic> json) {
    final mc = json['memberCount'] as Map<String, dynamic>?;
    final memberStatus = json['memberStatus'] as Map<String, dynamic>?;
    double parseDouble(dynamic v) =>
        v == null ? 0.0 : double.tryParse(v.toString()) ?? 0.0;
    int parseInt(dynamic v) => FormatUtil.parseInt(v) ?? 0;

    final uploadedBytes = parseInt(mc?['uploaded']);
    final downloadedBytes = parseInt(mc?['downloaded']);

    return MemberProfile(
      username: (json['username'] ?? '').toString(),
      bonus: parseDouble(mc?['bonus']),
      shareRate: parseDouble(mc?['shareRate']),
      uploadedBytes: uploadedBytes,
      downloadedBytes: downloadedBytes,
      uploadedBytesString: Formatters.dataFromBytes(uploadedBytes),
      downloadedBytesString: Formatters.dataFromBytes(downloadedBytes),
      passKey: null, // M-Team类型不提供passKey
      lastAccess: Formatters.parseDateTimeCustom(
        memberStatus?['lastBrowse']?.toString(),
        fieldName: 'lastAccess',
      ),
    );
  }

  @override
  Future<TorrentSearchResult> searchTorrents({
    String? keyword,
    int pageNumber = 1,
    int pageSize = 30,
    int? onlyFav,
    Map<String, dynamic>? additionalParams,
  }) async {
    final requestData = <String, Object>{
      'visible': 1,
      'pageNumber': pageNumber,
      'pageSize': pageSize,
      if (keyword != null && keyword.trim().isNotEmpty)
        'keyword': keyword.trim(),
      'onlyFav': ?onlyFav,
    };

    // 合并额外参数
    if (additionalParams != null) {
      additionalParams.forEach((key, value) {
        requestData[key] = value;
      });
    }

    try {
      final resp = await _dio.post(
        '/api/torrent/search',
        data: requestData,
        options: Options(contentType: 'application/json'),
      );

      final data = resp.data as Map<String, dynamic>;
      if (data['code']?.toString() != '0') {
        throw SiteApiException(
          message: '搜索失败: ${data['message'] ?? '未知错误'}',
          responseData: data,
        );
      }

      final searchData = data['data'] as Map<String, dynamic>;
      final rawList = (searchData['data'] as List? ?? []);

      Map<String, dynamic> historyMap = {};
      Map<String, dynamic> peerMap = {};

      // Query download history for all torrent IDs
      if (_siteConfig.features.supportHistory && rawList.isNotEmpty) {
        try {
          final tids = rawList.map((e) => (e['id'] ?? '').toString()).toList();
          final historyData = await queryHistory(tids: tids);
          historyMap = historyData['historyMap'] as Map<String, dynamic>? ?? {};
          peerMap = historyData['peerMap'] as Map<String, dynamic>? ?? {};
        } catch (e) {
          // If history query fails, continue with empty history
        }
      }

      return _parseTorrentSearchResult(
        searchData,
        historyMap: historyMap,
        peerMap: peerMap,
      );
    } catch (e) {
      throw ApiExceptionAdapter.wrapError(e, '搜索种子');
    }
  }

  @override
  Future<TorrentDetail> fetchTorrentDetail(
    String id, {
    String? description,
    String? detailUrl,
  }) async {
    try {
      // 如果调用者已经传入了详情描述，则直接使用，不再请求 API
      if (description != null && description.isNotEmpty) {
        return TorrentDetail(descr: description, descrHtml: description);
      }

      // CBG requires a JSON request here; standard M-Team uses multipart.
      final resp = await _dio.post(
        '/api/torrent/detail',
        data: _isCbgApi ? {'id': id} : FormData.fromMap({'id': id}),
        options: Options(
          contentType: _isCbgApi ? 'application/json' : 'multipart/form-data',
        ),
      );

      final data = resp.data as Map<String, dynamic>;
      if (data['code']?.toString() != '0') {
        throw SiteApiException(
          message: '获取种子详情失败: ${data['message'] ?? '未知错误'}',
          responseData: data,
        );
      }

      return _parseTorrentDetail(data['data'] as Map<String, dynamic>);
    } catch (e) {
      throw ApiExceptionAdapter.wrapError(e, '获取种子详情');
    }
  }

  /// 解析 M-Team 站点的种子详情数据
  TorrentDetail _parseTorrentDetail(Map<String, dynamic> json) {
    return TorrentDetail(descr: (json['descr'] ?? '').toString());
  }

  /// 解析 M-Team 站点的种子搜索结果数据
  TorrentSearchResult _parseTorrentSearchResult(
    Map<String, dynamic> json, {
    Map<String, dynamic>? historyMap,
    Map<String, dynamic>? peerMap,
  }) {
    int parseInt(dynamic v) => FormatUtil.parseInt(v) ?? 0;
    final list = (json['data'] as List? ?? const []).cast<dynamic>();
    return TorrentSearchResult(
      pageNumber: parseInt(json['pageNumber']),
      pageSize: parseInt(json['pageSize']),
      total: parseInt(json['total']),
      totalPages: parseInt(json['totalPages']),
      items: list
          .map(
            (e) => _parseTorrentItem(
              e as Map<String, dynamic>,
              historyMap: historyMap,
              peerMap: peerMap,
            ),
          )
          .toList(),
    );
  }

  /// CBG search responses may contain paths relative to the API origin.
  String? _resolveCbgImageUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    if (!uri.hasScheme && !uri.hasAuthority && uri.path.isEmpty) return null;
    final resolved = uri.hasScheme
        ? uri
        : Uri.parse(SiteConfig.cbgApiUrl).resolveUri(uri);
    if ((resolved.scheme != 'http' && resolved.scheme != 'https') ||
        resolved.host.isEmpty ||
        resolved.userInfo.isNotEmpty) {
      return null;
    }
    return uri.hasScheme ? value : resolved.toString();
  }

  /// 解析 M-Team 站点的种子项目数据
  TorrentItem _parseTorrentItem(
    Map<String, dynamic> json, {
    Map<String, dynamic>? historyMap,
    Map<String, dynamic>? peerMap,
  }) {
    int parseInt(dynamic v) => FormatUtil.parseInt(v) ?? 0;
    bool parseBool(dynamic v) =>
        v == true || v.toString().toLowerCase() == 'true';
    final status = (json['status'] as Map<String, dynamic>?) ?? const {};
    final promotionRule =
        (status['promotionRule'] as Map<String, dynamic>?) ?? const {};
    final rawImages = json['imageList'] as List? ?? const [];
    final imgs = _isCbgApi
        ? rawImages
              .whereType<String>()
              .map(_resolveCbgImageUrl)
              .whereType<String>()
              .toList()
        : rawImages.map((e) => e.toString()).toList();

    // 优先使用promotionRule中的字段，如果不存在则使用status中的字段
    var discount =
        promotionRule['discount']?.toString() ?? status['discount']?.toString();
    var discountEndTime =
        promotionRule['endTime']?.toString() ??
        status['discountEndTime']?.toString();
    final toppingLevel = FormatUtil.parseInt(status['toppingLevel']);
    final toppingEndTime = status['toppingEndTime']?.toString();
    if (toppingLevel != null && toppingLevel == 1) {
      discount = "FREE";
      discountEndTime = toppingEndTime;
    }
    // if ((discount ?? '').toUpperCase() == 'FREE') {
    //   discountEndTime =
    //       Formatters.laterDateTime(discountEndTime, toppingEndTime) ?? '';
    // }

    final name = (json['name'] ?? '').toString();
    final smallDescr = (json['smallDescr'] ?? '').toString();

    // 1. 从 name 中提取标签
    // 1. 从 name 中提取标签
    final nameTags = TagType.matchTags(name);

    // 2. 从 labelsNew 中提取标签
    final labelsNew = json['labelsNew'];
    if (labelsNew is List) {
      for (var label in labelsNew) {
        final labelStr = label.toString();
        // 尝试映射标签
        final mapped = _parseTagType(labelStr);
        if (mapped != null && !nameTags.contains(mapped)) {
          nameTags.add(mapped);
        }
      }
    }

    final id = (json['id'] ?? '').toString();
    DownloadStatus downloadStatus = DownloadStatus.none;
    if (historyMap != null && historyMap.containsKey(id)) {
      final history = historyMap[id] as Map<String, dynamic>;
      final timesCompleted =
          FormatUtil.parseInt(history['timesCompleted']) ?? 0;
      if (timesCompleted > 0) {
        downloadStatus = DownloadStatus.completed;
      } else if (peerMap != null && peerMap.containsKey(id)) {
        downloadStatus = DownloadStatus.downloading;
      }
    }

    return TorrentItem(
      id: id,
      name: name,
      smallDescr: smallDescr, // 使用原始描述
      discount: _parseDiscountType(discount),
      discountEndTime: discountEndTime != null
          ? Formatters.parseDateTimeCustom(
              discountEndTime,
              fieldName: 'discountEndTime',
            )
          : null,
      downloadUrl: null,
      seeders: parseInt(status['seeders']),
      leechers: parseInt(status['leechers']),
      sizeBytes: parseInt(json['size']),
      imageList: imgs,
      cover: imgs.isNotEmpty ? imgs.first : '',
      downloadStatus: downloadStatus,
      collection: parseBool(json['collection']),
      createdDate: Formatters.parseDateTimeCustom(
        json['createdDate']?.toString(),
        fieldName: 'createdDate',
      ),
      doubanRating: (json['doubanRating'] ?? 'N/A').toString(),
      imdbRating: (json['imdbRating'] ?? 'N/A').toString(),
      isTop: (toppingLevel ?? 0) > 0,
      tags: nameTags,
      comments: parseInt(status['comments'] ?? 0),
    );
  }

  @override
  Future<String> genDlToken({required String id, String? url}) async {
    try {
      final form = FormData.fromMap({'id': id});
      final resp = await _dio.post(
        '/api/torrent/genDlToken',
        data: form,
        options: Options(contentType: 'multipart/form-data'),
      );

      final data = resp.data as Map<String, dynamic>;
      if (data['code']?.toString() != '0') {
        throw SiteApiException(
          message: '生成下载链接失败: ${data['message'] ?? '未知错误'}',
          responseData: data,
        );
      }
      final dlUrl = (data['data'] ?? '').toString();
      if (dlUrl.isEmpty) {
        throw SiteApiException(message: '下载链接为空', responseData: data);
      }
      return dlUrl;
    } catch (e) {
      throw ApiExceptionAdapter.wrapError(e, '生成下载链接');
    }
  }

  @override
  Future<Map<String, dynamic>> queryHistory({
    required List<String> tids,
  }) async {
    try {
      final resp = await _dio.post(
        '/api/tracker/queryHistory',
        data: {'tids': tids},
        options: Options(contentType: 'application/json'),
      );

      final data = resp.data as Map<String, dynamic>;
      if (data['code']?.toString() != '0') {
        throw SiteApiException(
          message: '查询下载历史失败: ${data['message'] ?? '未知错误'}',
          responseData: data,
        );
      }
      return data['data'] as Map<String, dynamic>;
    } catch (e) {
      throw ApiExceptionAdapter.wrapError(e, '查询下载历史');
    }
  }

  @override
  Future<void> toggleCollection({
    required String torrentId,
    required bool make,
  }) async {
    try {
      final formData = FormData.fromMap({'id': torrentId, 'make': make});

      final resp = await _dio.post(
        '/api/torrent/collection',
        data: formData,
        options: Options(contentType: 'multipart/form-data'),
      );

      final data = resp.data as Map<String, dynamic>;
      if (data['code']?.toString() != '0') {
        throw SiteApiException(
          message: '收藏操作失败: ${data['message'] ?? '未知错误'}',
          responseData: data,
        );
      }
    } catch (e) {
      throw ApiExceptionAdapter.wrapError(e, '收藏操作');
    }
  }

  @override
  Future<bool> testConnection() async {
    try {
      await fetchMemberProfile();
      return true;
    } catch (e) {
      return false;
    }
  }

  @override
  Future<TorrentCommentList> fetchComments(
    String id, {
    int pageNumber = 1,
    int pageSize = 20,
  }) async {
    try {
      final requestData = {
        'type': 'TORRENT',
        'relationId': id,
        'pageNumber': pageNumber,
        'pageSize': pageSize,
      };

      final resp = await _dio.post(
        '/api/comment/fetchList',
        data: requestData,
        options: Options(contentType: 'application/json'),
      );

      final data = resp.data as Map<String, dynamic>;
      if (data['code']?.toString() != '0') {
        throw SiteApiException(
          message: '获取评论失败: ${data['message'] ?? '未知错误'}',
          responseData: data,
        );
      }

      return TorrentCommentList.fromJson(data['data'] as Map<String, dynamic>);
    } catch (e) {
      throw ApiExceptionAdapter.wrapError(e, '获取评论');
    }
  }

  @override
  Future<List<SearchCategoryConfig>> getSearchCategories() async {
    // 从JSON配置文件中加载默认的分类配置，通过baseUrl匹配
    return await SiteConfigService.getDefaultSearchCategories(
      _siteConfig.baseUrl,
    );
  }
}
