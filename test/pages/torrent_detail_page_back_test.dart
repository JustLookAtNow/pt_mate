import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/pages/torrent_detail_page.dart';
import 'package:pt_mate/widgets/torrent_text_contrast.dart';
import 'package:pt_mate/services/api/api_service.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final storage = StorageService.instance;
  late _TestWebViewPlatform webViewPlatform;
  InAppWebViewPlatform? previousPlatform;

  setUp(() {
    SharedPreferences.setMockInitialValues({StorageKeys.autoLoadImages: false});
    storage.resetForTest();
    ApiService.instance.clearAdapters();
    previousPlatform = InAppWebViewPlatform.instance ?? _TestWebViewPlatform();
    webViewPlatform = _TestWebViewPlatform();
    InAppWebViewPlatform.instance = webViewPlatform;
  });

  tearDown(() {
    ApiService.instance.clearAdapters();
    storage.resetForTest();
    InAppWebViewPlatform.instance = previousPlatform;
  });

  Future<void> openDetail(
    WidgetTester tester, {
    SiteConfig? siteConfig,
    String? description,
    Brightness brightness = Brightness.light,
    ImageProvider? cover,
    String subtitle = '',
    String title = '测试种子',
    SiteFeatures features = const SiteFeatures(
      supportDownload: false,
      supportCollection: false,
    ),
    TargetPlatform platform = TargetPlatform.iOS,
  }) async {
    if (siteConfig != null) {
      await tester.runAsync(() => ApiService.instance.getAdapter(siteConfig));
    }
    await tester.pumpWidget(
      Provider<StorageService>.value(
        value: storage,
        child: MaterialApp(
          theme: ThemeData(
            platform: platform,
            brightness: brightness,
            cardTheme: brightness == Brightness.dark
                ? const CardThemeData(color: Color(0xff1c2452))
                : null,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => TorrentDetailPage(
                      torrentItem: TorrentItem(
                        id: '42',
                        name: title,
                        smallDescr: subtitle,
                        discount: DiscountType.free,
                        tags: const [TagType.fourK],
                        discountEndTime: null,
                        downloadUrl: '',
                        description: description,
                        seeders: 0,
                        leechers: 0,
                        sizeBytes: 0,
                        createdDate: DateTime(2026),
                        imageList: const [],
                        cover: cover == null
                            ? ''
                            : 'https://example.invalid/cover.png',
                      ),
                      coverProvider: cover,
                      siteFeatures: features,
                      downloaderConfigs: const [],
                      siteConfig: siteConfig,
                    ),
                  ),
                ),
                child: const Text('种子列表'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('种子列表'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
  }

  Future<void> swipeBack(WidgetTester tester) async {
    await tester.dragFrom(const Offset(1, 200), const Offset(650, 0));
    await tester.pumpAndSettle();
  }

  SiteConfig webSite({bool nativeDetail = false}) => SiteConfig(
    id: 'back-test',
    name: '测试站点',
    baseUrl: 'https://example.invalid',
    siteType: SiteType.nexusphpweb,
    features: SiteFeatures(nativeDetail: nativeDetail),
  );

  const surface = Color(0xff1c2452);
  double contrast(Color color) =>
      (color.computeLuminance() + .05) / (surface.computeLuminance() + .05);

  test('夜间 BBCode 修正黑色和深蓝色，保留明亮文字与字重', () {
    final tag = DetailColorTag(surface);
    TextStyle styled(String hex) => tag.transformStyle(
      const TextStyle(fontWeight: FontWeight.bold),
      {hex: ''},
    );
    expect(contrast(styled('#000000').color!), greaterThanOrEqualTo(4.5));
    expect(contrast(styled('#000080').color!), greaterThanOrEqualTo(4.5));
    expect(styled('#000080').fontWeight, FontWeight.bold);
    expect(styled('#ffff00').color, const Color(0xffffff00));
  });

  for (final brightness in Brightness.values) {
    testWidgets('详情 HTML 文字对比度与自带背景 ${brightness.name}', (tester) async {
      await openDetail(
        tester,
        siteConfig: webSite(nativeDetail: true),
        brightness: brightness,
        description:
            '<p style="color:black">黑色</p><p style="background-color:transparent;color:#111111">透明底</p>'
            '<p><font color="#000080">深蓝</font></p>'
            '<p><span style="color:rgb(30,30,30)">深灰</span></p>'
            '<p style="color:#ffff00">亮黄</p>'
            '<div style="background-color:white"><p style="color:#000000">白底黑字</p></div>',
      );
      await tester.pumpAndSettle();
      Color textColor(String label) {
        final rich = tester.widget<RichText>(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == label,
          ),
        );
        Color? color;
        rich.text.visitChildren((span) {
          if (span.toPlainText() == label) color = span.style?.color ?? color;
          return true;
        });
        return color ?? rich.text.style!.color!;
      }

      if (brightness == Brightness.dark) {
        for (final label in ['黑色', '深蓝', '深灰', '透明底']) {
          expect(
            contrast(textColor(label)),
            greaterThanOrEqualTo(4.5),
            reason: label,
          );
        }
      } else {
        expect(textColor('黑色'), Colors.black);
        expect(textColor('深蓝'), const Color(0xff000080));
      }
      expect(textColor('亮黄'), const Color(0xffffff00));
      expect(textColor('白底黑字'), Colors.black);
    });
  }

  for (final width in [360.0, 1000.0]) {
    for (final imageWidth in [160, 90, 60]) {
      testWidgets('详情封面 ${imageWidth}x90 与完整标题 ${width}px', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 760);
        addTearDown(tester.view.reset);
        final provider = MemoryImage(Uint8List(1));
        final frame = (await tester.runAsync(
          () => createTestImage(width: imageWidth, height: 90),
        ))!;
        imageCache.putIfAbsent(
          provider,
          () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: frame)),
          ),
        );
        final subtitle = '国英双语音轨 简繁中文字幕 ' * 12;
        final title =
            'Blue Planet II S01 2017 2160p UHD BluRay HDR10 HEVC DTS-HD MA 5.1';
        await openDetail(
          tester,
          siteConfig: webSite(nativeDetail: true),
          description: '<p>种子描述</p>',
          features: const SiteFeatures(),
          cover: provider,
          subtitle: subtitle,
          title: title,
        );
        await tester.pumpAndSettle();
        final photo = find.image(provider);
        final bounds = tester.getRect(photo);
        final heading = tester.getRect(find.text(title));
        expect(tester.widget<Text>(find.text(title)).maxLines, isNull);
        expect(tester.widget<Text>(find.text(subtitle)).maxLines, isNull);
        final download = tester.getCenter(find.text('下载'));
        final favorite = tester.getCenter(find.text('收藏'));
        if (imageWidth > 90) {
          expect(bounds.width / bounds.height, closeTo(16 / 9, .01));
          expect(tester.widget<Image>(photo).fit, BoxFit.contain);
          expect(download.dy, favorite.dy);
          expect(
            tester.getTopLeft(find.text('影片简介')).dx,
            lessThan(bounds.center.dx),
          );
          if (width <= 768) {
            expect(heading.top, greaterThan(bounds.bottom));
          } else {
            expect(heading.left, greaterThan(bounds.right));
            expect(download.dx, greaterThan(bounds.right));
          }
        } else {
          expect(heading.left, greaterThan(bounds.right));
          if (width > 768) expect(download.dy, lessThan(favorite.dy));
        }
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets('详情摘要与操作布局 ${width}px', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 760);
      addTearDown(tester.view.reset);
      await openDetail(
        tester,
        siteConfig: webSite(nativeDetail: true),
        description: '<p>种子描述</p>',
        features: const SiteFeatures(),
      );
      await tester.pumpAndSettle();
      expect(find.text('FREE'), findsOneWidget);
      expect(find.text('4K'), findsOneWidget);
      expect(find.text('评论'), findsNothing);
      final download = tester.getCenter(find.text('下载'));
      final favorite = tester.getCenter(find.text('收藏'));
      final intro = tester.getTopLeft(find.text('影片简介'));
      if (width <= 768) {
        expect(download.dy, favorite.dy);
        expect(download.dy, lessThan(intro.dy));
      } else {
        expect(download.dy, lessThan(favorite.dy));
        expect(download.dx, lessThan(intro.dx));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('iOS 详情加载失败时左边缘右滑返回列表', (tester) async {
    await openDetail(tester);
    expect(find.textContaining('加载失败:'), findsOneWidget);
    expect(find.text('下载'), findsNothing);
    expect(find.text('收藏'), findsNothing);

    await swipeBack(tester);

    expect(find.byType(TorrentDetailPage), findsNothing);
    expect(find.text('种子列表'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 原生详情左边缘右滑返回列表', (tester) async {
    await openDetail(
      tester,
      siteConfig: webSite(nativeDetail: true),
      description: '<p>种子描述</p>',
    );
    await tester.pumpAndSettle();
    expect(find.text('种子描述', findRichText: true), findsOneWidget);

    await swipeBack(tester);

    expect(find.byType(TorrentDetailPage), findsNothing);
    expect(find.text('种子列表'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 侧滑跟随手指且取消后仍可再次返回', (tester) async {
    await openDetail(tester, siteConfig: webSite());
    final controller = webViewPlatform.controller;
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    final gesture = await tester.startGesture(const Offset(1, 200));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    expect(navigator.userGestureInProgress, isTrue);
    expect(tester.getTopLeft(find.byType(Scaffold).last).dx, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.byType(TorrentDetailPage), findsOneWidget);
    expect(controller.stopLoadingCalls, 0);
    expect(controller.loadUrls, isEmpty);

    await swipeBack(tester);

    expect(find.byType(TorrentDetailPage), findsNothing);
    expect(controller.goBackCalls, 0);
    expect(controller.stopLoadingCalls, 1);
    expect(controller.loadUrls, ['about:blank']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 网页有历史时侧滑直接退出且忽略退出后的网页回调', (tester) async {
    await openDetail(tester, siteConfig: webSite());
    final webView = webViewPlatform.webView!;
    final controller = webViewPlatform.controller;
    final wrappedController = webView.controllerFromPlatform(controller);

    await swipeBack(tester);

    expect(find.text('种子列表'), findsOneWidget);
    expect(controller.canGoBackCalls, 0);
    expect(controller.goBackCalls, 0);
    expect(controller.stopLoadingCalls, 1);
    expect(controller.loadUrls, ['about:blank']);

    final url = WebUri('https://example.invalid/details.php?id=42');
    webView.params.onLoadStart!(wrappedController, url);
    webView.params.onLoadStop!(wrappedController, url);
    webView.params.onReceivedError!(
      wrappedController,
      WebResourceRequest(url: url, isForMainFrame: true),
      WebResourceError(type: WebResourceErrorType.UNKNOWN, description: '已退出'),
    );
    webView.params.onWebViewCreated!(wrappedController);
    await tester.pump();
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 导航栏返回直接退出有历史的网页详情', (tester) async {
    await openDetail(tester, siteConfig: webSite());

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.byType(TorrentDetailPage), findsNothing);
    expect(webViewPlatform.controller.canGoBackCalls, 0);
    expect(webViewPlatform.controller.goBackCalls, 0);
    expect(webViewPlatform.controller.stopLoadingCalls, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Android 系统返回先退网页历史，无历史后退出并只清理一次', (tester) async {
    await openDetail(
      tester,
      siteConfig: webSite(),
      platform: TargetPlatform.android,
    );
    final controller = webViewPlatform.controller;

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(TorrentDetailPage), findsOneWidget);
    expect(controller.goBackCalls, 1);
    expect(controller.stopLoadingCalls, 0);

    controller.hasHistory = false;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(TorrentDetailPage), findsNothing);
    expect(find.text('种子列表'), findsOneWidget);
    expect(controller.stopLoadingCalls, 1);
    expect(controller.loadUrls, ['about:blank']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('iOS 详情请求未完成时仍可侧滑退出', (tester) async {
    final client = _PendingHttpClient();
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = _PendingHttpOverrides(client);
    try {
      await openDetail(
        tester,
        siteConfig: SiteConfig(
          id: 'loading-test',
          name: '加载中站点',
          baseUrl: 'https://example.invalid',
          siteType: SiteType.nexusphp,
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await swipeBack(tester);

      expect(find.byType(TorrentDetailPage), findsNothing);
      expect(find.text('种子列表'), findsOneWidget);
    } finally {
      client.request.completeError(const SocketException('测试请求结束'));
      // Dio 的错误拦截器通过事件队列逐层传播，清空其零延时任务。
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      HttpOverrides.global = previousOverrides;
    }
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}

class _TestWebViewPlatform extends InAppWebViewPlatform {
  final controller = _TestWebViewController();
  _TestWebViewWidget? webView;

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) => webView = _TestWebViewWidget(params, controller);
}

class _TestWebViewWidget extends PlatformInAppWebViewWidget {
  final _TestWebViewController controller;
  bool created = false;

  _TestWebViewWidget(super.params, this.controller) : super.implementation();

  @override
  Widget build(BuildContext context) {
    if (!created) {
      created = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        params.onWebViewCreated?.call(controllerFromPlatform(controller));
      });
    }
    return const SizedBox.expand();
  }

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  void dispose() {}
}

class _TestWebViewController extends PlatformInAppWebViewController {
  bool hasHistory = true;
  int canGoBackCalls = 0;
  int goBackCalls = 0;
  int stopLoadingCalls = 0;
  final List<String> loadUrls = [];

  _TestWebViewController()
    : super.implementation(
        const PlatformInAppWebViewControllerCreationParams(id: 1),
      );

  @override
  Future<bool> canGoBack() async {
    canGoBackCalls++;
    return hasHistory;
  }

  @override
  Future<void> goBack() async => goBackCalls++;

  @override
  Future<void> stopLoading() async => stopLoadingCalls++;

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async => loadUrls.add(urlRequest.url.toString());
}

class _PendingHttpOverrides extends HttpOverrides {
  final _PendingHttpClient client;
  _PendingHttpOverrides(this.client);

  @override
  HttpClient createHttpClient(SecurityContext? context) => client;
}

class _PendingHttpClient implements HttpClient {
  final request = Completer<HttpClientRequest>();

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => request.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
