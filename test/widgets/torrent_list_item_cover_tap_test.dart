import 'dart:typed_data';

import 'package:pt_mate/widgets/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/widgets/torrent_list_item.dart';

void main() {
  TorrentItem buildTorrent({String cover = 'https://example.invalid/c.jpg'}) {
    return TorrentItem(
      id: 't1',
      name: 'Cover tap test',
      smallDescr: '',
      sizeBytes: 0,
      seeders: 0,
      leechers: 0,
      createdDate: DateTime(2026),
      discountEndTime: null,
      downloadUrl: '',
      imageList: const [],
      cover: cover,
      downloadStatus: DownloadStatus.none,
      discount: DiscountType.normal,
      collection: false,
      isTop: false,
      tags: const [],
    );
  }

  testWidgets('已加载的封面直接传递原图且不重载小图', (tester) async {
    final bytes = Uint8List(1);
    Uint8List? received;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TorrentCover(
            torrent: buildTorrent(),
            isMobile: true,
            hasDouban: false,
            hasImdb: false,
            onTap: (data) => received = data,
          ),
        ),
      ),
    );
    final cover = find.byType(CachedNetworkImage);
    final state = tester.state(cover);
    tester.widget<CachedNetworkImage>(cover).imageBuilder!(
      tester.element(cover),
      bytes,
      const SizedBox(),
    );
    await tester.tap(find.byType(TorrentCover));
    await tester.pump();
    expect(received, same(bytes));
    expect(tester.state(cover), same(state));
  });

  testWidgets('无封面数据时通知画廊加载并重试小图', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TorrentCover(
            torrent: buildTorrent(),
            isMobile: true,
            hasDouban: false,
            hasImdb: false,
            onTap: (data) {
              expect(data, isNull);
              tapped = true;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TorrentCover));
    await tester.pump();

    expect(tapped, isTrue);
    expect(
      find.byKey(const ValueKey('https://example.invalid/c.jpg::1')),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('未设置 onCoverTap 时点击封面走内置重载逻辑', (tester) async {
    const coverUrl = 'https://example.invalid/builtin.jpg';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TorrentCover(
            torrent: buildTorrent(cover: coverUrl),
            isMobile: true,
            hasDouban: false,
            hasImdb: false,
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('$coverUrl::0')), findsOneWidget);
    await tester.tap(find.byType(TorrentCover));
    await tester.pump();
    // 内置行为：无缓存数据时点击会触发重载（reloadKey 递增）
    expect(find.byKey(const ValueKey('$coverUrl::1')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
  });
}
