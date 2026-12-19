import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/widgets/torrent_list_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeStorageService implements StorageService {
  final List<SiteConfig> sites;

  FakeStorageService({this.sites = const []});

  @override
  List<SiteConfig>? get siteConfigsCache => sites;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.instance.resetForTest();
  });

  Widget createWidgetUnderTest({
    required double width,
    required TorrentItem torrent,
    bool homeCard = false,
    bool showCover = false,
    bool isAggregateMode = false,
    String? siteName,
    List<SiteConfig> siteConfigs = const [],
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: MultiProvider(
              providers: [
                Provider<StorageService>(
                  create: (_) => FakeStorageService(sites: siteConfigs),
                ),
                ChangeNotifierProvider(
                  create: (_) =>
                      DisplaySettingsManager(StorageService.instance),
                ),
              ],
              child: TorrentListItem(
                torrent: torrent,
                isSelected: false,
                isSelectionMode: false,
                presentation: homeCard
                    ? TorrentListPresentation.homeCard
                    : TorrentListPresentation.standard,
                showCoverSetting: showCover,
                isAggregateMode: isAggregateMode,
                siteName: siteName,
              ),
            ),
          ),
        ),
      ),
    );
  }

  TorrentItem createDiscountTorrent({
    DateTime? discountEndTime,
    String description = '',
  }) {
    return TorrentItem(
      id: 'discount-test',
      name: 'Discount Test Torrent',
      smallDescr: description,
      sizeBytes: 1024,
      seeders: 1,
      leechers: 0,
      createdDate: DateTime.parse('2023-10-27T10:00:00Z'),
      discountEndTime: discountEndTime,
      downloadUrl: '',
      imageList: const [],
      cover: '',
      downloadStatus: DownloadStatus.none,
      discount: DiscountType.free,
      collection: false,
      isTop: false,
      doubanRating: '0',
      imdbRating: '0',
      tags: const [],
    );
  }

  for (final width in [350.0, 460.0, 600.0]) {
    testWidgets('home card layout at $width dp', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width == 350 ? 374 : 1200, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final torrent = createDiscountTorrent(description: '高清剧集' * 20);
      for (final showCover in [true, false]) {
        await tester.pumpWidget(
          createWidgetUnderTest(
            width: width,
            torrent: torrent,
            homeCard: true,
            showCover: showCover,
          ),
        );
        expect(tester.takeException(), isNull);
        final title = find.text(torrent.name);
        expect(tester.widget<Text>(title).maxLines, 2);
        expect(tester.widget<Text>(find.text(torrent.smallDescr)).maxLines, 2);
        expect(
          tester.getTopLeft(find.text('FREE')).dy,
          lessThan(tester.getTopLeft(title).dy),
        );
        if (showCover) {
          expect(
            tester.getTopRight(find.byType(TorrentCover)).dx,
            lessThan(tester.getTopLeft(title).dx),
          );
        } else {
          expect(find.byType(TorrentCover), findsNothing);
        }
        if (width > 350) {
          expect(
            tester.getCenter(find.byTooltip('收藏')).dy,
            lessThan(tester.getCenter(find.byTooltip('下载')).dy),
          );
        }
      }
    });
  }

  testWidgets('discount badge formats remaining hours and minutes', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      createWidgetUnderTest(
        width: 360,
        torrent: createDiscountTorrent(
          discountEndTime: DateTime.now().add(
            const Duration(hours: 1, minutes: 59),
          ),
        ),
      ),
    );
    expect(find.text('FREE 1h'), findsOneWidget);

    await tester.pumpWidget(
      createWidgetUnderTest(
        width: 360,
        torrent: createDiscountTorrent(
          discountEndTime: DateTime.now().add(
            const Duration(minutes: 35, seconds: 30),
          ),
        ),
      ),
    );
    expect(find.text('FREE 35m'), findsOneWidget);

    await tester.pumpWidget(
      createWidgetUnderTest(
        width: 360,
        torrent: createDiscountTorrent(
          discountEndTime: DateTime.now().add(const Duration(seconds: 30)),
        ),
      ),
    );
    expect(find.text('FREE 0m'), findsOneWidget);
  });

  testWidgets('discount badge omits time when expired or without end time', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      createWidgetUnderTest(
        width: 360,
        torrent: createDiscountTorrent(
          discountEndTime: DateTime.now().subtract(const Duration(seconds: 1)),
        ),
      ),
    );
    expect(find.text('FREE'), findsOneWidget);

    await tester.pumpWidget(
      createWidgetUnderTest(width: 360, torrent: createDiscountTorrent()),
    );
    expect(find.text('FREE'), findsOneWidget);
  });

  testWidgets('mobile torrent size stays on one line on narrow screens', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final torrent = TorrentItem(
      id: '1',
      name: 'Once and Forever 2023 S01 Complete 2160p WEB-DL HEVC DDP5.1',
      smallDescr: '曾少年【全35集】【4K高码+杜比环绕】',
      sizeBytes: (174.90 * 1024 * 1024 * 1024).round(),
      seeders: 18,
      leechers: 96,
      createdDate: DateTime.parse('2023-10-27T10:00:00Z'),
      discountEndTime: null,
      downloadUrl: '',
      imageList: [],
      cover: '',
      downloadStatus: DownloadStatus.none,
      discount: DiscountType.free,
      collection: false,
      isTop: false,
      doubanRating: '0',
      imdbRating: '0',
      tags: const [TagType.fourK, TagType.h265, TagType.webDl],
    );

    await tester.pumpWidget(
      createWidgetUnderTest(width: 360, torrent: torrent),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    final sizeFinder = find.text('174.90 GB');
    expect(sizeFinder, findsOneWidget);
    expect(
      find.ancestor(of: sizeFinder, matching: find.byType(FittedBox)),
      findsOneWidget,
    );

    final sizeText = tester.widget<Text>(sizeFinder);
    expect(sizeText.maxLines, 1);
    expect(sizeText.softWrap, isFalse);
  });

  testWidgets('aggregate site chip sits below inline ratings without cover', (
    WidgetTester tester,
  ) async {
    final torrent = TorrentItem(
      id: '2',
      name: 'Test Torrent',
      smallDescr: 'Test Description',
      sizeBytes: 1024,
      seeders: 10,
      leechers: 5,
      createdDate: DateTime.parse('2023-10-27T10:00:00Z'),
      discountEndTime: null,
      downloadUrl: '',
      imageList: [],
      cover: 'https://example.com/cover.jpg',
      downloadStatus: DownloadStatus.none,
      discount: DiscountType.normal,
      collection: false,
      isTop: false,
      doubanRating: '8.5',
      imdbRating: '7.2',
      tags: const [],
    );

    await tester.pumpWidget(
      createWidgetUnderTest(
        width: 360,
        torrent: torrent,
        isAggregateMode: true,
        siteName: 'LightSite',
        siteConfigs: const [
          SiteConfig(
            id: 'light',
            name: 'LightSite',
            baseUrl: 'https://example.com',
            siteColor: 0xFFFFF59D,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('豆 8.5'), findsOneWidget);
    expect(find.text('IMDB 7.2'), findsOneWidget);
    expect(find.text('LightSite'), findsOneWidget);

    final ratingBottom = tester.getBottomLeft(find.text('豆 8.5')).dy;
    final siteTop = tester.getTopLeft(find.text('LightSite')).dy;
    expect(siteTop, greaterThan(ratingBottom));
  });

  testWidgets('aggregate site chip uses readable text and site border color', (
    WidgetTester tester,
  ) async {
    const siteColor = Color(0xFFFFF59D);
    final torrent = TorrentItem(
      id: '3',
      name: 'Test Torrent',
      smallDescr: 'Test Description',
      sizeBytes: 1024,
      seeders: 10,
      leechers: 5,
      createdDate: DateTime.parse('2023-10-27T10:00:00Z'),
      discountEndTime: null,
      downloadUrl: '',
      imageList: [],
      cover: '',
      downloadStatus: DownloadStatus.none,
      discount: DiscountType.normal,
      collection: false,
      isTop: false,
      doubanRating: '0',
      imdbRating: '0',
      tags: const [],
    );

    await tester.pumpWidget(
      createWidgetUnderTest(
        width: 360,
        torrent: torrent,
        isAggregateMode: true,
        siteName: 'LightSite',
        siteConfigs: const [
          SiteConfig(
            id: 'light',
            name: 'LightSite',
            baseUrl: 'https://example.com',
            siteColor: 0xFFFFF59D,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final siteNameText = tester.widget<Text>(find.text('LightSite'));
    expect(siteNameText.style?.color, Colors.black);

    final siteBorderFinder = find.byWidgetPredicate((widget) {
      if (widget is! Container) return false;
      final decoration = widget.decoration;
      if (decoration is! BoxDecoration) return false;
      final border = decoration.border;
      if (border is! Border) return false;
      return border.top.color == siteColor.withValues(alpha: 0.65);
    });
    expect(siteBorderFinder, findsOneWidget);
  });

  testWidgets('aggregate site chip does not increase item height', (
    WidgetTester tester,
  ) async {
    final torrent = TorrentItem(
      id: '4',
      name: 'Test Torrent',
      smallDescr: 'Test Description',
      sizeBytes: 1024,
      seeders: 10,
      leechers: 5,
      createdDate: DateTime.parse('2023-10-27T10:00:00Z'),
      discountEndTime: null,
      downloadUrl: '',
      imageList: [],
      cover: '',
      downloadStatus: DownloadStatus.none,
      discount: DiscountType.normal,
      collection: false,
      isTop: false,
      doubanRating: '0',
      imdbRating: '0',
      tags: const [],
    );

    await tester.pumpWidget(
      createWidgetUnderTest(width: 360, torrent: torrent),
    );
    await tester.pumpAndSettle();
    final normalHeight = tester.getSize(find.byType(TorrentListItem)).height;

    await tester.pumpWidget(
      createWidgetUnderTest(
        width: 360,
        torrent: torrent,
        isAggregateMode: true,
        siteName: 'LightSite',
        siteConfigs: const [
          SiteConfig(
            id: 'light',
            name: 'LightSite',
            baseUrl: 'https://example.com',
            siteColor: 0xFFFFF59D,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final aggregateHeight = tester.getSize(find.byType(TorrentListItem)).height;

    expect(aggregateHeight, normalHeight);
  });
}
