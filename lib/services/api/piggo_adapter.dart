import 'dart:convert';

import 'package:dio/dio.dart';

import '../../models/app_models.dart';
import '../../utils/format.dart';
import '../network/network_timeout_settings.dart';
import 'api_exceptions.dart';
import 'html_extractor.dart';
import 'site_adapter.dart';

/// PigGo Lab API; never send account credentials to web or tracker URLs.
class PigGoAdapter implements SiteAdapter {
  PigGoAdapter({Dio? client})
    : _client = client ?? NetworkTimeoutSettings.instance.createDio();

  static const _api = 'https://api.piggo.me/v1/api';
  static const _web = 'https://piggo.me';
  final Dio _client;

  @override
  late final SiteConfig siteConfig;

  @override
  Future<void> init(SiteConfig config) async {
    siteConfig = config;
  }

  static Map<String, dynamic> _object(Object? value) =>
      value is Map<String, dynamic> ? value : const {};
  static int? _int(Object? value) =>
      value is int ? value : int.tryParse(value?.toString() ?? '');
  static String _text(Object? value) => value is String ? value : '';

  Future<Map<String, dynamic>> _post(
    String path, {
    Map<String, dynamic> body = const {},
    String? token,
  }) async {
    final key = (token ?? siteConfig.apiKey ?? '').trim();
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(key)) {
      throw const SiteAuthenticationException(
        message: '请在猪猪网个人中心的安全设定中创建存取令牌，再填入站点设置',
      );
    }

    final Response<dynamic> response;
    try {
      response = await _client.post<dynamic>(
        '$_api$path',
        data: body,
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {
            'Accept': Headers.jsonContentType,
            'Authorization': 'Bearer $key',
          },
          followRedirects: false,
          validateStatus: (_) => true,
        ),
      );
    } on DioException catch (error) {
      // Never propagate request options, response HTML, or echoed credentials.
      final timeout = ApiExceptionAdapter.timeoutTypeOf(error);
      if (timeout != null) {
        throw SiteNetworkException(timeoutType: timeout);
      }
      throw const SiteServiceException(message: '无法连接猪猪网实验室接口');
    }

    final rawBody = response.data;
    if (response.statusCode == 403 &&
        rawBody is String &&
        rawBody.contains('Attention Required! | Cloudflare')) {
      throw const CloudflareChallengeException();
    }
    final envelope = _object(rawBody);
    final data = _object(envelope['data']);
    final status = response.statusCode;
    if (data['code'] == 'notice_unread') {
      throw const SiteServiceException(
        message: '猪猪网有必读公告，请在站点前台读完后重试',
        statusCode: 403,
      );
    }
    if (status == 401) {
      throw const SiteAuthenticationException(
        message: '猪猪网存取令牌无效，或站点已关闭实验室接口',
        statusCode: 401,
      );
    }
    if (status != 200 ||
        _int(envelope['code']) != 0 ||
        envelope['data'] is! Map<String, dynamic>) {
      throw SiteServiceException(
        statusCode: status,
        message: switch (status) {
          403 => '猪猪网拒绝操作：权限不足或下载条件不满足',
          404 => '猪猪网资源不存在或当前账号不可见',
          422 => '猪猪网不接受该请求参数',
          429 => '猪猪网请求过于频繁，请稍后再试',
          _ => '猪猪网实验室接口响应异常',
        },
      );
    }
    return data;
  }

  @override
  Future<MemberProfile> fetchMemberProfile({String? apiKey}) async {
    final data = await _post('/me', token: apiKey);
    final user = _object(data['user']);
    final name = _text(user['username']);
    final id = _int(user['id']);
    if (id == null || name.isEmpty) {
      throw const SiteServiceException(message: '猪猪网未返回有效的用户资料');
    }
    final stats = _object(user['stats']);
    final uploadedText = stats['uploaded']?.toString() ?? '';
    final downloadedText = stats['downloaded']?.toString() ?? '';
    final uploaded =
        _int(stats['uploaded']) ??
        TypedConverter.parseSizeToBytes(uploadedText.replaceAll(',', ''));
    final downloaded =
        _int(stats['downloaded']) ??
        TypedConverter.parseSizeToBytes(downloadedText.replaceAll(',', ''));
    return MemberProfile(
      username: name,
      userId: '$id',
      bonus: double.tryParse(stats['bonus']?.toString() ?? '') ?? 0,
      shareRate: downloaded > 0
          ? uploaded / downloaded
          : (uploaded > 0 ? double.infinity : 0),
      uploadedBytes: uploaded,
      downloadedBytes: downloaded,
      uploadedBytesString: uploadedText,
      downloadedBytesString: downloadedText,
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
    if (onlyFav == 1) {
      throw const SiteServiceException(message: '猪猪网实验室接口不支持收藏筛选');
    }
    final page = pageNumber < 1 ? 1 : pageNumber;
    final size = pageSize.clamp(1, 100);
    final q = keyword?.trim();
    final filters = additionalParams ?? const {};
    final data = await _post(
      '/torrents',
      body: {
        if (q != null && q.isNotEmpty) 'q': q,
        for (final field in const [
          'section_id',
          'category_id',
          'douban_id',
          'imdb_id',
          'tmdb_id',
          'tmdb_kind',
        ])
          if (filters[field] != null) field: filters[field],
        'page': page,
        'per_page': size,
      },
    );
    final items = data['items'];
    if (items is! List) {
      throw const SiteServiceException(message: '猪猪网未返回有效的搜索列表');
    }
    return TorrentSearchResult(
      pageNumber: _int(data['page']) ?? page,
      pageSize: _int(data['per_page']) ?? size,
      total: _int(data['total']) ?? 0,
      totalPages: _int(data['pages']) ?? 0,
      items: items
          .map(_object)
          .where((item) => (_int(item['id']) ?? 0) > 0)
          .map(_item)
          .toList(),
    );
  }

  static String _id(String id) {
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(id)) {
      throw const SiteServiceException(message: '猪猪网种子编号无效');
    }
    return id;
  }

  static Uri? _sameSiteUrl(Object? value) {
    if (value is! String || value.trim().isEmpty) return null;
    final parsed = Uri.tryParse(value.trim());
    if (parsed == null) return null;
    final uri = Uri.parse(_web).resolveUri(parsed);
    if (uri.scheme != 'https' ||
        (uri.host != 'piggo.me' && uri.host != 'api.piggo.me') ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443) {
      return null;
    }
    return uri;
  }

  static String _pageUrl(Map<String, dynamic> item, String id) {
    final uri = _sameSiteUrl(item['page_url']);
    return uri != null && uri.host == 'piggo.me' && uri.path == '/detail/$id'
        ? uri.toString()
        : '$_web/detail/$id';
  }

  static TorrentItem _item(Map<String, dynamic> item) {
    final id = _int(item['id']).toString();
    final name = _text(item['name']);
    return TorrentItem(
      id: id,
      name: name,
      smallDescr: _text(item['small_descr']),
      discountEndTime: null,
      downloadUrl: null,
      detailUrl: _pageUrl(item, id),
      seeders: _int(item['seeders']) ?? 0,
      leechers: _int(item['leechers']) ?? 0,
      sizeBytes: _int(item['size']) ?? 0,
      createdDate: Formatters.parseDateTimeCustom(
        _text(item['added_at']),
        fieldName: 'added_at',
      ),
      imageList: const [],
      cover: _text(item['cover']),
      tags: TagType.matchTags(name),
    );
  }

  @override
  Future<TorrentDetail> fetchTorrentDetail(
    String id, {
    String? description,
    String? detailUrl,
  }) async {
    final safeId = _id(id);
    final item = await _post('/torrents/$safeId');
    if (_int(item['id'])?.toString() != safeId) {
      throw const SiteServiceException(message: '猪猪网未返回对应的种子详情');
    }
    final subtitle = _text(item['small_descr']);
    return TorrentDetail(
      descr: subtitle.isNotEmpty ? subtitle : '完整简介请打开猪猪网详情页查看。',
      webviewUrl: _pageUrl(item, safeId),
    );
  }

  @override
  Future<String> genDlToken({required String id, String? url}) async {
    final data = await _post('/torrents/${_id(id)}/download-link');
    final link = _sameSiteUrl(data['url']);
    if (link == null || !link.path.startsWith('/v1/web/torrents/$id/dl/')) {
      throw const SiteServiceException(message: '猪猪网返回了无效的下载链接');
    }
    return link.toString();
  }

  @override
  Future<bool> testConnection() async {
    await fetchMemberProfile();
    return true;
  }

  @override
  Future<List<SearchCategoryConfig>> getSearchCategories() async {
    final data = await _post('/catalog');
    final sections = (data['sections'] as List? ?? const []).map(_object);
    final categories = (data['categories'] as List? ?? const []).map(_object);
    final result = <SearchCategoryConfig>[
      const SearchCategoryConfig(
        id: 'all',
        displayName: '全部',
        parameters: '{}',
      ),
    ];
    for (final section in sections) {
      final sectionId = _int(section['id']);
      final name = _text(section['name']);
      if (sectionId == null || name.isEmpty) continue;
      result.add(
        SearchCategoryConfig(
          id: 'section-$sectionId',
          displayName: name,
          parameters: jsonEncode({'section_id': sectionId}),
        ),
      );
      for (final category in categories) {
        final categoryId = _int(category['id']);
        final categoryName = _text(category['name']);
        if (_int(category['section_id']) != sectionId ||
            categoryId == null ||
            categoryName.isEmpty) {
          continue;
        }
        result.add(
          SearchCategoryConfig(
            id: 'category-$sectionId-$categoryId',
            displayName: '$name · $categoryName',
            parameters: jsonEncode({
              'section_id': sectionId,
              'category_id': [categoryId],
            }),
          ),
        );
      }
    }
    return result;
  }

  @override
  Future<TorrentCommentList> fetchComments(
    String id, {
    int pageNumber = 1,
    int pageSize = 20,
  }) async => throw UnsupportedError('猪猪网实验室接口不提供评论');

  @override
  Future<Map<String, dynamic>> queryHistory({
    required List<String> tids,
  }) async => throw UnsupportedError('猪猪网不支持按种子编号批量查询历史');

  @override
  Future<void> toggleCollection({
    required String torrentId,
    required bool make,
  }) async => throw UnsupportedError('猪猪网实验室接口不提供收藏');
}
