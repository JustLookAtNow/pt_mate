import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/app.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/providers/aggregate_search_provider.dart';
import 'package:pt_mate/services/aggregate_search_service.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/app_tokens.dart';
import 'package:pt_mate/services/theme/pigeon_motion.dart';
import 'package:pt_mate/services/theme/theme_manager.dart';
import 'package:pt_mate/widgets/tag_filter_bar.dart';
import 'package:pt_mate/widgets/torrent_list_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      StorageKeys.aggregateSearchSettings: jsonEncode(
        AggregateSearchSettings(
          searchConfigs: const [
            AggregateSearchConfig(id: 'all-sites', name: '所有站点', type: 'all'),
          ],
        ).toJson(),
      ),
    });
    StorageService.instance.resetForTest();
  });

  tearDown(() {
    StorageService.instance.resetForTest();
  });

  testWidgets('待授权的藏宝阁显示配置入口而不搜索', (tester) async {
    final appState = _FakeAppState(
      const SiteConfig(
        id: 'cbg-old',
        name: '藏宝阁',
        baseUrl: SiteConfig.cbgApiUrl,
        templateId: 'cbg',
        requiresReauthorization: true,
      ),
    );
    final search = _FakeHomeSearchExecutor();
    await _pumpHome(tester, appState, search, expectInitialSearch: false);
    expect(search.invocations, isEmpty);
    expect(find.text(SiteConfig.cbgReauthorizationMessage), findsOneWidget);
    expect(find.text('立即配置'), findsOneWidget);
    expect(find.text('未找到相关种子'), findsNothing);
  });

  testWidgets('320 宽首页分类为单行，彩色标签可换行并使用数字评分', (tester) async {
    const category = '超长电影分类与流媒体原盘中文字幕国际版本及每周精选合集';
    final appState = _FakeAppState(
      _site('site-a', '站点 A', firstCategory: category),
    );
    final search = _FakeHomeSearchExecutor();
    await _pumpHome(tester, appState, search, width: 320);
    final item = TorrentItem(
      id: 'many-tags',
      name: '双评分资源',
      smallDescr: '一条用于检查多行标签的资源',
      discount: DiscountType.free,
      discountEndTime: null,
      downloadUrl: null,
      seeders: 1026,
      leechers: 265,
      sizeBytes: 1024,
      createdDate: DateTime.now(),
      imageList: const [],
      cover: '',
      doubanRating: '豆瓣评分 8.3',
      imdbRating: '7.9/10',
      isTop: true,
      tags: const [
        TagType.official,
        TagType.chinese,
        TagType.chineseTraditional,
        TagType.mandarin,
        TagType.fourK,
        TagType.h265,
        TagType.webDl,
        TagType.dovi,
        TagType.blueRay,
      ],
    );
    search.invocations.single.complete(items: [item]);
    await tester.pumpAndSettle();

    final card = find.byType(TorrentListItem);
    Finder inCard(String label) =>
        find.descendant(of: card, matching: find.text(label));
    final categoryText = find.text(category);
    final categoryTooltip = find.byWidgetPredicate(
      (widget) => widget is Tooltip && widget.message == category,
    );
    expect(tester.widget<Text>(categoryText).maxLines, 1);
    expect(tester.widget<Text>(categoryText).overflow, TextOverflow.ellipsis);
    expect(find.text('PT Mate'), findsNothing);
    expect(find.byIcon(Icons.menu), findsOneWidget);
    expect(
      tester.widget<TagFilterBar>(find.byType(TagFilterBar)).compact,
      isTrue,
    );
    expect(
      find.ancestor(of: categoryText, matching: categoryTooltip),
      findsOneWidget,
    );
    expect(find.widgetWithText(OutlinedButton, '收藏'), findsOneWidget);
    expect(
      tester.getTopLeft(inCard('Blu-ray')).dy,
      greaterThan(tester.getTopLeft(inCard('官方')).dy),
    );
    expect(
      tester.getBottomLeft(inCard('Blu-ray')).dy,
      lessThan(tester.getTopLeft(inCard('双评分资源')).dy),
    );
    final webDlChip = tester.widget<Container>(
      find
          .ancestor(of: inCard('WEB-DL'), matching: find.byType(Container))
          .first,
    );
    expect(
      (webDlChip.decoration! as BoxDecoration).color,
      Color.lerp(Colors.white, TagType.webDl.color, .48),
    );

    void expectNumericRatings() {
      expect(tester.widget<Text>(inCard('7.9')).semanticsLabel, 'IMDb 7.9');
      expect(tester.widget<Text>(inCard('8.3')).semanticsLabel, '豆瓣 8.3');
      expect(find.text('IMDB 7.9/10'), findsNothing);
      expect(find.text('豆 豆瓣评分 8.3'), findsNothing);
    }

    expectNumericRatings();
    final cover = tester.getSize(find.byType(TorrentCover));
    expect(cover.aspectRatio, closeTo(160 / 241, 0.0001));
    final settings = tester.element(card).read<DisplaySettingsManager>();
    await settings.setShowCoverImages(false);
    await tester.pumpAndSettle();

    expect(find.byType(TorrentCover), findsNothing);
    expectNumericRatings();
    expect(inCard('1026'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('home-feed-category')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-search-dialog')), findsOneWidget);
    expect(categoryTooltip, findsWidgets);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('手机点搜索框自动聚焦，键盘弹出后仍能输入和提交', (tester) async {
    final appState = _FakeAppState(_site('site-a', '站点 A'));
    final search = _FakeHomeSearchExecutor();
    await _pumpHome(tester, appState, search, width: 320);
    search.invocations.single.complete(items: [_item('1', '初始资源')]);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('home-feed-search')));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    final field = find.byKey(const ValueKey('search-keyword-field'));
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .focusNode
          .hasFocus,
      isTrue,
    );
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    final keyboardTop =
        tester.view.physicalSize.height / tester.view.devicePixelRatio - 300;
    await tester.enterText(field, '测试关键词');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('清空关键词'));
    await tester.pumpAndSettle();
    expect(find.text('测试关键词'), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.getRect(field).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(field).bottom, lessThan(keyboardTop));
    expect(
      tester
          .getRect(find.byKey(const ValueKey('home-search-submit-button')))
          .bottom,
      lessThanOrEqualTo(keyboardTop),
    );
  });

  testWidgets('桌面首页双列卡片并保留排序与标签包含和排除', (tester) async {
    final appState = _FakeAppState(_site('site-a', '站点 A'));
    final search = _FakeHomeSearchExecutor();
    await _pumpHome(tester, appState, search, width: 1440);
    search.invocations.single.complete(
      items: [
        _item('small', '较小资源', imdb: '7.9', douban: '8.3').copyWith(
          tags: const [TagType.chinese],
          comments: 6,
          collection: true,
          downloadStatus: DownloadStatus.completed,
        ),
        _item('large', '较大资源', imdb: '7.2').copyWith(sizeBytes: 16 * 1024),
      ],
    );
    await tester.pumpAndSettle();

    expect(
      tester.getCenter(find.byKey(const ValueKey('home-feed-sort'))).dy,
      tester.getCenter(find.byKey(const ValueKey('home-feed-category'))).dy,
    );
    final cards = find.byType(TorrentListItem);
    expect(cards, findsNWidgets(2));
    expect(tester.getTopLeft(cards.first).dy, tester.getTopLeft(cards.last).dy);
    expect(
      tester.getTopRight(cards.first).dx,
      lessThanOrEqualTo(tester.getTopLeft(cards.last).dx),
    );
    expect(find.byIcon(Icons.chat_bubble_outline), findsNWidgets(2));
    expect(find.byTooltip('已完成'), findsOneWidget);
    expect(find.byTooltip('下载'), findsNWidgets(2));
    final covers = find.byType(TorrentCover);
    expect(covers, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final cover = tester.getSize(covers.at(i));
      expect(cover.aspectRatio, closeTo(160 / 241, 0.0001));
    }
    final douban = find.text('豆 8.3');
    final imdbOnly = find.text('IMDB 7.2');
    expect(find.descendant(of: covers, matching: douban), findsNothing);
    expect(
      tester.getTopLeft(douban).dx,
      lessThan(tester.getTopLeft(imdbOnly).dx),
    );
    expect(
      tester.getBottomLeft(douban).dy,
      lessThan(tester.getTopLeft(find.text('较小资源')).dy),
    );

    Future<void> sortBySize() async {
      await tester.tap(find.byKey(const ValueKey('home-feed-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('按大小排序'));
      await tester.pumpAndSettle();
    }

    double position(String title) => tester.getTopLeft(find.text(title)).dx;
    await sortBySize();
    expect(position('较大资源'), lessThan(position('较小资源')));
    await sortBySize();
    expect(position('较小资源'), lessThan(position('较大资源')));

    final filter = find.descendant(
      of: find.byType(TagFilterBar),
      matching: find.text('中字'),
    );
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(find.text('较小资源'), findsOneWidget);
    expect(find.text('较大资源'), findsNothing);
    await tester.longPress(filter);
    await tester.pumpAndSettle();
    expect(find.text('较小资源'), findsNothing);
    expect(find.text('较大资源'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机滚动后仍可搜索和打开切站弹窗', (tester) async {
    final initialSite = _site('site-a', '初始站点');
    final otherSite = _site('site-b', '候选站点');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      StorageKeys.siteConfigs,
      jsonEncode([initialSite.toJson(), otherSite.toJson()]),
    );
    final storage = StorageService.instance;
    storage.overridePlatformForTest(TargetPlatform.iOS);
    FlutterSecureStorage.setMockInitialValues({});
    await tester.runAsync(() async {
      await storage.initializeSecureStorage();
      expect(await storage.loadSiteConfigs(), hasLength(2));
    });
    final appState = _FakeAppState(initialSite, switchTargets: [otherSite]);
    final search = _FakeHomeSearchExecutor();
    await _pumpHome(tester, appState, search);
    search.invocations.single.complete(
      items: List.generate(30, (index) => _item('$index', '初始资源 $index')),
    );
    await tester.pumpAndSettle();

    final controller = tester
        .widget<ListView>(
          find.byWidgetPredicate(
            (widget) => widget is ListView && widget.controller != null,
          ),
        )
        .controller!;
    controller.jumpTo(350);
    await tester.pumpAndSettle();
    expect(_homeSearchButton().hitTestable(), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('home-feed-switch-site')));
      await storage.loadSiteConfigs();
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('候选站点'));
      await Future<void>.delayed(Duration.zero);
    });
    await _pumpUntil(tester, () => search.invocations.length == 2);
    expect(search.invocations.last.siteConfig.id, otherSite.id);
    search.invocations.last.complete(items: [_item('other', '候选站点资源')]);
    await _finishNotifications(tester);
    expect(find.text('候选站点资源'), findsOneWidget);
  });

  testWidgets('站点切换后忽略旧站点延迟返回的内容', (tester) async {
    final siteA = _site('site-a', '站点 A');
    final siteB = _site('site-b', '站点 B');
    final appState = _FakeAppState(siteA);
    final search = _FakeHomeSearchExecutor();

    await _pumpHome(tester, appState, search);
    expect(search.invocations, hasLength(1));
    expect(search.invocations.single.siteConfig.id, siteA.id);

    appState.selectSite(siteB);
    await _pumpUntil(tester, () => search.invocations.length == 2);
    expect(search.invocations.last.siteConfig.id, siteB.id);

    search.invocations.last.complete(items: [_item('new', '新站点内容')]);
    await tester.pump();
    await tester.pump();
    expect(find.text('新站点内容'), findsOneWidget);

    search.invocations.first.complete(items: [_item('old', '旧站点内容')]);
    await tester.pump();
    await tester.pump();

    expect(find.text('新站点内容'), findsOneWidget);
    expect(find.text('旧站点内容'), findsNothing);
  });

  for (final appearance in PigeonTheme.values) {
    for (final width in [768.0, 769.0]) {
      testWidgets('${appearance.label}首页右下角双按钮及末项留白（宽度 $width）', (
        tester,
      ) async {
        final themes = ThemeManager(StorageService.instance);
        addTearDown(themes.dispose);
        await tester.pump();
        await themes.select(appearance);
        final search = _FakeHomeSearchExecutor();
        await _pumpHome(
          tester,
          _FakeAppState(_site('site-a', '站点 A')),
          search,
          width: width,
          theme: appearance == PigeonTheme.moon
              ? themes.darkTheme
              : themes.lightTheme,
        );
        search.invocations.single.complete(
          items: List.generate(12, (i) => _item('$i', '资源 $i')),
        );
        await tester.pumpAndSettle();
        final site = find.byKey(const ValueKey('home-feed-switch-site'));
        final button = find.byKey(const ValueKey('home-feed-search'));
        final a = tester.getRect(site);
        final b = tester.getRect(button);
        expect(b.right, width - kFloatingActionButtonMargin);
        expect(b.bottom, 852 - kFloatingActionButtonMargin);
        if (width <= 768) {
          expect(a.size, const Size.square(48));
          expect(b.size, a.size);
          expect(a.right, b.right);
          expect(a.bottom, lessThan(b.top));
          expect(find.byTooltip('切换站点'), findsOneWidget);
          expect(find.byTooltip('搜索'), findsOneWidget);
        } else {
          expect(a.bottom, b.bottom);
          expect(a.right, lessThan(b.left));
          expect(find.text('切换站点'), findsOneWidget);
          expect(find.text('搜索'), findsOneWidget);
        }
        Material surface(Finder action) => tester.widget<Material>(
          find.descendant(of: action, matching: find.byType(Material)),
        );
        expect(surface(site).color, PigeonPalette.gold);
        expect(surface(button).color, PigeonPalette.orange);
        for (final action in [site, button]) {
          expect(surface(action).textStyle?.color, PigeonPalette.ink);
          expect(
            surface(action).shadowColor,
            Theme.of(tester.element(action)).cardTheme.shadowColor,
          );
        }
        final list = find.byType(TorrentListItem);
        await tester.drag(list.first, const Offset(0, -4000));
        await tester.pumpAndSettle();
        expect(find.text('资源 11'), findsOneWidget);
        expect(tester.getBottomLeft(list.last).dy, lessThan(a.top));
        expect(site, findsNothing);
        expect(button, findsNothing);
        await tester.drag(list.last, const Offset(0, 100));
        await tester.pumpAndSettle();
        expect(tester.getRect(site), a);
        expect(tester.getRect(button), b);
      });
    }
  }

  for (final width in [320.0, 1440.0]) {
    testWidgets('首页悬浮搜索后页头显示已提交的关键词（宽度 $width）', (tester) async {
      final appState = _FakeAppState(_site('site-a', '站点 A'));
      final search = _FakeHomeSearchExecutor();
      await _pumpHome(tester, appState, search, width: width);
      search.invocations.single.complete(items: []);
      await tester.pumpAndSettle();

      final button = find.byKey(const ValueKey('home-feed-search'));
      final field = find.byKey(const ValueKey('search-keyword-field'));
      final submit = find.byKey(const ValueKey('home-search-submit-button'));
      final keyword = List.filled(12, '星际穿越').join(' ');
      Finder label(String text) =>
          find.descendant(of: find.byType(AppBar), matching: find.text(text));
      Future<void> openSearch() async {
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      expect(label(keyword), findsNothing);
      await openSearch();
      await tester.enterText(field, '  $keyword  ');
      await tester.tap(submit);
      await _pumpUntil(tester, () => search.invocations.length == 2);
      expect(search.invocations.last.keyword, keyword);
      search.invocations.last.complete(items: []);
      await tester.pumpAndSettle();
      final keywordLabel = tester.widget<Text>(label(keyword));
      expect(keywordLabel.maxLines, 1);
      expect(keywordLabel.overflow, TextOverflow.ellipsis);
      expect(tester.takeException(), isNull);

      await openSearch();
      expect(tester.widget<TextField>(field).controller!.text.trim(), keyword);
      await tester.enterText(field, '未提交的新词');
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect(label(keyword), findsOneWidget);
      expect(search.invocations, hasLength(2));

      await openSearch();
      await tester.enterText(field, '   ');
      await tester.tap(submit);
      await _pumpUntil(tester, () => search.invocations.length == 3);
      expect(search.invocations.last.keyword, isNull);
      search.invocations.last.complete(items: []);
      await tester.pumpAndSettle();
      expect(label(keyword), findsNothing);
    });
  }

  testWidgets('分类切换后旧请求失败不会覆盖结果或提前结束加载', (tester) async {
    final appState = _FakeAppState(_site('site-a', '站点 A'));
    final search = _FakeHomeSearchExecutor();

    await _pumpHome(tester, appState, search);
    expect(search.invocations, hasLength(1));
    expect(search.invocations.first.additionalParams, {'category': 'first'});

    await tester.tap(_homeSearchButton());
    await _pumpUntil(
      tester,
      () => find
          .byKey(const ValueKey('home-search-dialog'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.tap(find.byKey(const ValueKey('category-item-1')));
    await tester.tap(find.byKey(const ValueKey('home-search-submit-button')));
    await _pumpUntil(tester, () => search.invocations.length == 2);

    expect(search.invocations.last.additionalParams, {'category': 'second'});

    search.invocations.first.completeError(StateError('旧请求失败'));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('旧请求失败'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    search.invocations.last.complete(items: [_item('second', '第二分类内容')]);
    await tester.pump();
    await tester.pump();

    expect(find.text('第二分类内容'), findsOneWidget);
    await tester.pump(PigeonMotion.exit);
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('小屏刷新失败在筛选下方重试并恢复列表', (tester) async {
    final appState = _FakeAppState(_site('site-a', '站点 A'));
    final search = _FakeHomeSearchExecutor();
    await _pumpHome(tester, appState, search);
    search.invocations.single.completeError(Exception('连接超时'));
    await tester.pumpAndSettle();
    expect(find.text('连接超时'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('刷新失败')).dy,
      greaterThan(tester.getBottomLeft(find.byType(TagFilterBar)).dy),
    );
    await tester.tap(find.text('重试'));
    await _pumpUntil(tester, () => search.invocations.length == 2);
    expect(search.invocations.last.pageNumber, 1);
    search.invocations.last.complete(items: [_item('visible', '恢复内容')]);
    await tester.pumpAndSettle();
    expect(find.text('刷新失败'), findsNothing);
    expect(find.text('恢复内容'), findsOneWidget);
  });

  testWidgets('分页请求固定使用下一页页码并追加到当前结果', (tester) async {
    final appState = _FakeAppState(_site('site-a', '站点 A'));
    final search = _FakeHomeSearchExecutor();

    await _pumpHome(tester, appState, search);
    final firstPageItems = List.generate(
      30,
      (index) => _item('page-1-$index', '第一页内容 $index'),
    );
    search.invocations.single.complete(
      items: firstPageItems,
      totalPages: 2,
      total: 31,
    );
    await tester.pump();
    await tester.pump();

    final torrentList = find.byWidgetPredicate(
      (widget) => widget is ListView && widget.controller != null,
    );
    expect(torrentList, findsOneWidget);
    await tester.drag(torrentList, const Offset(0, -5000));
    await _pumpUntil(tester, () => search.invocations.length == 2);

    expect(search.invocations.last.pageNumber, 2);
    search.invocations.last.complete(
      items: [_item('page-2', '第二页内容')],
      totalPages: 2,
      total: 31,
    );
    await tester.pump();
    await tester.pump();

    await tester.drag(torrentList, const Offset(0, 5000));
    await tester.pump();
    expect(find.text('第一页内容 0'), findsOneWidget);
    await tester.drag(torrentList, const Offset(0, -5000));
    await tester.pump();
    expect(find.text('第二页内容'), findsOneWidget);
  });
  testWidgets('选择聚合模式和取消面板不会发起搜索或改变首页', (tester) async {
    final appState = _FakeAppState(_site('site-a', '站点 A'));
    final search = _FakeHomeSearchExecutor();
    final aggregate = _FakeAggregateSearchService();
    await _pumpHome(
      tester,
      appState,
      search,
      aggregateSearchService: aggregate,
    );
    search.invocations.single.complete(items: [_item('home', '原站点内容')]);
    await tester.pumpAndSettle();

    await _openAggregateDialog(tester);
    await tester.enterText(
      find.byKey(const ValueKey('search-keyword-field')),
      '沙丘',
    );
    expect(aggregate.invocations, isEmpty);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();

    expect(find.text('原站点内容'), findsOneWidget);
    expect(search.invocations, hasLength(1));
    expect(aggregate.invocations, isEmpty);
    await tester.tap(_homeSearchButton());
    await tester.pumpAndSettle();
    expect(find.text('选择分类'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('search-keyword-field')))
          .controller!
          .text,
      isEmpty,
    );
  });

  testWidgets('聚合结果退出后恢复当前站点滚动位置和分页状态', (tester) async {
    final site = _site('site-a', '站点 A');
    final appState = _FakeAppState(site);
    final search = _FakeHomeSearchExecutor();
    final aggregate = _FakeAggregateSearchService();
    await _pumpHome(
      tester,
      appState,
      search,
      aggregateSearchService: aggregate,
    );
    search.invocations.single.complete(
      items: List.generate(30, (index) => _item('home-$index', '原内容 $index')),
      totalPages: 2,
      total: 31,
    );
    await tester.pumpAndSettle();
    final list = tester.widget<ListView>(
      find.byWidgetPredicate(
        (widget) => widget is ListView && widget.controller != null,
      ),
    );
    final controller = list.controller!;
    controller.jumpTo(400);
    await tester.pumpAndSettle();
    final offset = controller.offset;

    await _submitAggregate(tester, keyword: '沙丘');
    expect(search.invocations, hasLength(1));
    expect(aggregate.invocations.single.keyword, '沙丘');
    aggregate.invocations.single.complete([
      _aggregateItem('site-b', 'same-id', '聚合结果'),
    ]);
    await _finishNotifications(tester);
    expect(find.text('聚合搜索 - PT Mate'), findsOneWidget);
    expect(find.text('聚合结果'), findsOneWidget);
    expect(find.text('原内容 0'), findsNothing);
    expect(appState.site.id, site.id);
    expect(find.byKey(const ValueKey('home-feed-switch-site')), findsNothing);

    await tester.tap(_homeSearchButton());
    await tester.pumpAndSettle();
    expect(find.text('选择分类'), findsOneWidget);
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const ValueKey('home-search-mode-currentSite')),
          )
          .properties
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<Semantics>(
            find.byKey(const ValueKey('home-search-mode-aggregate')),
          )
          .properties
          .selected,
      isFalse,
    );
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(find.text('聚合结果'), findsOneWidget);
    expect(aggregate.invocations, hasLength(1));

    await tester.tap(find.text('返回当前站点'));
    await tester.pumpAndSettle();
    expect(find.text('聚合搜索 - PT Mate'), findsNothing);
    expect(controller.offset, closeTo(offset, 0.1));
    expect(search.invocations, hasLength(1));
    controller.jumpTo(controller.position.maxScrollExtent);
    await _pumpUntil(tester, () => search.invocations.length == 2);
    expect(search.invocations.last.pageNumber, 2);
    search.invocations.last.complete(items: [_item('next', '恢复后的第二页')]);
    await tester.pumpAndSettle();
  });

  testWidgets('聚合结果上滑隐藏搜索，反向滑动恢复，退出后显示首页双按钮', (tester) async {
    final search = _FakeHomeSearchExecutor();
    final aggregate = _FakeAggregateSearchService();
    await _pumpHome(
      tester,
      _FakeAppState(_site('site-a', '站点 A')),
      search,
      aggregateSearchService: aggregate,
    );
    search.invocations.single.complete(items: []);
    await tester.pumpAndSettle();
    await _submitAggregate(tester, keyword: '沙丘');
    aggregate.invocations.single.complete([
      for (var i = 0; i < 20; i++) _aggregateItem('site-b', '$i', '聚合结果 $i'),
    ]);
    await _finishNotifications(tester);
    const start = Offset(180, 500);
    await tester.dragFrom(start, const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(_homeSearchButton(), findsNothing);
    await tester.dragFrom(start, const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(_homeSearchButton().hitTestable(), findsOneWidget);
    await tester.dragFrom(start, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(_homeSearchButton(), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_homeSearchButton().hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('home-feed-switch-site')), findsOneWidget);
  });

  testWidgets('系统返回先退出聚合多选再恢复当前站点', (tester) async {
    final appState = _FakeAppState(_site('site-a', '站点 A'));
    final search = _FakeHomeSearchExecutor();
    final aggregate = _FakeAggregateSearchService();
    await _pumpHome(
      tester,
      appState,
      search,
      aggregateSearchService: aggregate,
    );
    search.invocations.single.complete(items: [_item('home', '原站点内容')]);
    await tester.pumpAndSettle();
    await _submitAggregate(tester);
    aggregate.invocations.single.complete([
      _aggregateItem('site-b', '1', '聚合条目'),
    ]);
    await _finishNotifications(tester);
    await tester.longPress(find.byKey(const ValueKey('site-b:1')));
    await tester.pumpAndSettle();
    expect(_homeSearchButton(), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('聚合搜索 - PT Mate'), findsOneWidget);
    expect(_homeSearchButton(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('原站点内容'), findsOneWidget);
    expect(search.invocations, hasLength(1));
  });

  testWidgets('退出进行中的聚合搜索后忽略迟到结果和完成通知', (tester) async {
    final appState = _FakeAppState(_site('site-a', '站点 A'));
    final search = _FakeHomeSearchExecutor();
    final aggregate = _FakeAggregateSearchService();
    await _pumpHome(
      tester,
      appState,
      search,
      aggregateSearchService: aggregate,
    );
    search.invocations.single.complete(items: [_item('home', '原站点内容')]);
    await tester.pumpAndSettle();
    await _submitAggregate(tester);
    final invocation = aggregate.invocations.single;
    await tester.tap(find.text('返回当前站点'));
    await tester.pumpAndSettle();
    expect(invocation.cancelToken!.isCancelled, isTrue);
    invocation.onSiteResults?.call([_aggregateItem('site-b', '1', '迟到聚合条目')]);
    invocation.complete([_aggregateItem('site-b', '1', '迟到聚合条目')]);
    await tester.pumpAndSettle();
    expect(find.text('原站点内容'), findsOneWidget);
    expect(find.text('迟到聚合条目'), findsNothing);
    expect(find.textContaining('搜索完成'), findsNothing);
    expect(search.invocations, hasLength(1));
  });

  testWidgets('单站请求尚未返回时仍能重新打开面板并改用聚合搜索', (tester) async {
    final appState = _FakeAppState(_site('site-a', '站点 A'));
    final search = _FakeHomeSearchExecutor();
    final aggregate = _FakeAggregateSearchService();
    await _pumpHome(
      tester,
      appState,
      search,
      aggregateSearchService: aggregate,
    );
    search.invocations.single.complete(items: [_item('home', '原站点内容')]);
    await tester.pumpAndSettle();
    await tester.tap(_homeSearchButton());
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('search-keyword-field')),
      '慢查询',
    );
    await tester.tap(find.byKey(const ValueKey('home-search-submit-button')));
    await _pumpUntil(tester, () => search.invocations.length == 2);
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(_homeSearchButton());
    await _pumpUntil(
      tester,
      () => find
          .byKey(const ValueKey('home-search-dialog'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('全站搜索'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('home-search-submit-button')));
    await _pumpUntil(tester, () => aggregate.invocations.isNotEmpty);

    search.invocations.last.complete(items: [_item('slow', '单站后台结果')]);
    aggregate.invocations.single.complete([
      _aggregateItem('site-b', '1', '聚合结果'),
    ]);
    await _finishNotifications(tester);
    expect(find.text('聚合结果'), findsOneWidget);
    expect(find.text('单站后台结果'), findsNothing);
  });

  testWidgets('不支持单站搜索时仍可从首页进入聚合搜索', (tester) async {
    final appState = _FakeAppState(
      const SiteConfig(
        id: 'browse-only',
        name: '不支持搜索的站点',
        baseUrl: 'https://browse-only.example',
        features: SiteFeatures(supportTorrentSearch: false),
      ),
    );
    final search = _FakeHomeSearchExecutor();
    final aggregate = _FakeAggregateSearchService();
    await _pumpHome(
      tester,
      appState,
      search,
      aggregateSearchService: aggregate,
      expectInitialSearch: false,
    );
    expect(_homeSearchButton(), findsOneWidget);
    await _submitAggregate(tester);
    aggregate.invocations.single.complete([
      _aggregateItem('site-b', '1', '其他站点结果'),
    ]);
    await _finishNotifications(tester);
    expect(find.text('其他站点结果'), findsOneWidget);
    expect(search.invocations, isEmpty);
  });
}

Future<void> _finishNotifications(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

Finder _homeSearchButton() => find.byWidgetPredicate(
  (widget) =>
      widget.key == const ValueKey('home-feed-search') ||
      widget.key == const ValueKey('home-search-fab'),
);

Future<void> _openAggregateDialog(WidgetTester tester) async {
  await tester.tap(_homeSearchButton());
  await tester.pumpAndSettle();
  await tester.tap(find.text('全站搜索'));
  await tester.pumpAndSettle();
}

Future<void> _submitAggregate(
  WidgetTester tester, {
  String keyword = '',
}) async {
  await _openAggregateDialog(tester);
  await tester.enterText(
    find.byKey(const ValueKey('search-keyword-field')),
    keyword,
  );
  await tester.tap(find.byKey(const ValueKey('home-search-submit-button')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _pumpHome(
  WidgetTester tester,
  _FakeAppState appState,
  _FakeHomeSearchExecutor search, {
  AggregateSearchService? aggregateSearchService,
  bool expectInitialSearch = true,
  double width = 393,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = Size(width, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: appState),
        ChangeNotifierProvider(create: (_) => AggregateSearchProvider()),
        Provider<StorageService>.value(value: StorageService.instance),
        ChangeNotifierProvider(
          create: (_) => DisplaySettingsManager(StorageService.instance),
        ),
      ],
      child: MaterialApp(
        theme: theme,
        home: HomePage(
          searchExecutor: search.call,
          aggregateSearchService: aggregateSearchService,
        ),
      ),
    ),
  );
  if (expectInitialSearch) {
    await _pumpUntil(tester, () => search.invocations.isNotEmpty);
  } else {
    await tester.pumpAndSettle();
  }
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 20 && !condition(); attempt++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}

SiteConfig _site(String id, String name, {String firstCategory = '第一分类'}) {
  return SiteConfig(
    id: id,
    name: name,
    baseUrl: 'https://$id.example',
    searchCategories: [
      SearchCategoryConfig(
        id: 'first',
        displayName: firstCategory,
        parameters: 'category: first',
      ),
      const SearchCategoryConfig(
        id: 'second',
        displayName: '第二分类',
        parameters: 'category: second',
      ),
    ],
  );
}

TorrentItem _item(String id, String name, {String? imdb, String? douban}) {
  return TorrentItem(
    id: id,
    name: name,
    smallDescr: '',
    discountEndTime: null,
    downloadUrl: null,
    seeders: 1,
    leechers: 0,
    sizeBytes: 1024,
    createdDate: DateTime(2026),
    imageList: const [],
    cover: '',
    imdbRating: imdb,
    doubanRating: douban,
  );
}

class _FakeAppState extends AppState {
  _FakeAppState(this._testSite, {this.switchTargets = const []});

  SiteConfig _testSite;
  final int _testConfigVersion = 1;
  final List<SiteConfig> switchTargets;

  @override
  SiteConfig get site => _testSite;

  @override
  bool get isInitialized => true;

  @override
  int get configVersion => _testConfigVersion;

  @override
  Future<void> setActiveSite(String siteId) async {
    selectSite(switchTargets.singleWhere((site) => site.id == siteId));
  }

  void selectSite(SiteConfig site) {
    _testSite = site;
    notifyListeners();
  }
}

class _FakeHomeSearchExecutor {
  final List<_HomeSearchInvocation> invocations = [];

  Future<TorrentSearchResult> call({
    required SiteConfig siteConfig,
    required String? keyword,
    required int pageNumber,
    required int pageSize,
    required int? onlyFav,
    required Map<String, dynamic>? additionalParams,
  }) {
    final invocation = _HomeSearchInvocation(
      siteConfig: siteConfig,
      keyword: keyword,
      pageNumber: pageNumber,
      pageSize: pageSize,
      additionalParams: additionalParams,
    );
    invocations.add(invocation);
    return invocation.future;
  }
}

class _HomeSearchInvocation {
  _HomeSearchInvocation({
    required this.siteConfig,
    required this.keyword,
    required this.pageNumber,
    required this.pageSize,
    required this.additionalParams,
  });

  final SiteConfig siteConfig;
  final String? keyword;
  final int pageNumber;
  final int pageSize;
  final Map<String, dynamic>? additionalParams;
  final Completer<TorrentSearchResult> _completer = Completer();

  Future<TorrentSearchResult> get future => _completer.future;

  void complete({
    required List<TorrentItem> items,
    int totalPages = 1,
    int? total,
  }) {
    _completer.complete(
      TorrentSearchResult(
        pageNumber: pageNumber,
        pageSize: pageSize,
        total: total ?? items.length,
        totalPages: totalPages,
        items: items,
      ),
    );
  }

  void completeError(Object error) {
    _completer.completeError(error);
  }
}

AggregateSearchResultItem _aggregateItem(
  String siteId,
  String torrentId,
  String name,
) => AggregateSearchResultItem(
  siteId: siteId,
  siteName: siteId,
  torrent: _item(torrentId, name),
);

class _FakeAggregateSearchService implements AggregateSearchService {
  final List<_AggregateInvocation> invocations = [];

  @override
  Future<AggregateSearchResult> performAggregateSearch({
    required String keyword,
    required String configId,
    required Function(AggregateSearchProgress) onProgress,
    int maxResultsPerSite = 30,
    AggregateSearchCancelToken? cancelToken,
    Set<String>? targetSiteIds,
    AggregateSearchSiteResultsCallback? onSiteResults,
  }) {
    final invocation = _AggregateInvocation(
      keyword,
      cancelToken,
      onSiteResults,
    );
    invocations.add(invocation);
    onProgress(const AggregateSearchProgress(totalSites: 1, completedSites: 0));
    return invocation.completer.future;
  }
}

class _AggregateInvocation {
  _AggregateInvocation(this.keyword, this.cancelToken, this.onSiteResults);

  final String keyword;
  final AggregateSearchCancelToken? cancelToken;
  final AggregateSearchSiteResultsCallback? onSiteResults;
  final Completer<AggregateSearchResult> completer = Completer();

  void complete(List<AggregateSearchResultItem> items) {
    completer.complete(
      AggregateSearchResult(
        items: items,
        errors: const {},
        totalSites: 1,
        successSites: 1,
      ),
    );
  }
}
