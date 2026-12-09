import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/utils/eink.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EInkGridMetrics', () {
    test('calculates detailed comic grid without partial rows', () {
      // Typical 7-inch e-reader portrait logical viewport (~480x640)
      final metrics = EInkGridMetrics.forComicGrid(
        width: 480,
        height: 640,
        briefMode: false,
        scale: 1.0,
      );
      expect(metrics.crossAxisCount, 1);
      expect(metrics.rowCount, 4); // 4 * 152 = 608 <= 640
      expect(metrics.itemsPerPage, 4);
      expect(metrics.rowCount * metrics.itemHeight <= 640, isTrue);
    });

    test('calculates brief comic grid for wide tablet viewport', () {
      final metrics = EInkGridMetrics.forComicGrid(
        width: 600,
        height: 800,
        briefMode: true,
        scale: 1.0,
      );
      expect(metrics.crossAxisCount, 4); // ceil(600 / 192) = 4
      expect(metrics.rowCount, greaterThanOrEqualTo(3));
      expect(metrics.itemsPerPage, metrics.crossAxisCount * metrics.rowCount);
      expect(metrics.rowCount * metrics.itemHeight <= 800, isTrue);
    });

    test('calculates chapter fixed-height grid accurately', () {
      final metrics = EInkGridMetrics.forFixedHeightGrid(
        width: 500,
        height: 400,
        maxCrossAxisExtent: 250,
        itemHeight: 48,
      );
      expect(metrics.crossAxisCount, 2);
      expect(metrics.rowCount, 8); // floor(400 / 48) = 8
      expect(metrics.itemsPerPage, 16);
    });

    test('handles tiny viewports safely without zero items', () {
      final metrics = EInkGridMetrics.forComicGrid(
        width: 100,
        height: 50,
        briefMode: false,
        scale: 1.0,
      );
      expect(metrics.crossAxisCount, 1);
      expect(metrics.rowCount, 1);
      expect(metrics.itemsPerPage, 1);
      expect(metrics.itemHeight, lessThanOrEqualTo(50));
    });

    test('pageCount, clampPage, and sliceRange handle boundaries', () {
      expect(EInkGridMetrics.pageCount(0, 8), 1);
      expect(EInkGridMetrics.pageCount(1, 8), 1);
      expect(EInkGridMetrics.pageCount(8, 8), 1);
      expect(EInkGridMetrics.pageCount(9, 8), 2);

      expect(EInkGridMetrics.clampPage(-2, 20, 8), 0);
      expect(EInkGridMetrics.clampPage(99, 20, 8), 2);

      expect(EInkGridMetrics.sliceRange(0, 20, 8), (0, 8));
      expect(EInkGridMetrics.sliceRange(1, 20, 8), (8, 16));
      expect(EInkGridMetrics.sliceRange(2, 20, 8), (16, 20));
      expect(EInkGridMetrics.sliceRange(0, 0, 8), (0, 0));
    });
  });

  group('PageTurnKeyManager', () {
    tearDown(() {
      appdata.settings['enableEInkMode'] = false;
      appdata.settings['reverseEInkPhysicalKeys'] = false;
    });

    test('routes to highest-priority active handler and respects LIFO', () {
      final log = <String>[];
      final listHandler = PageTurnHandler(
        priority: 50,
        isActive: () => true,
        onPrev: () => log.add('list:prev'),
        onNext: () => log.add('list:next'),
      );
      final readerHandler = PageTurnHandler(
        priority: 100,
        isActive: () => true,
        onPrev: () => log.add('reader:prev'),
        onNext: () => log.add('reader:next'),
      );
      final inactiveDrawer = PageTurnHandler(
        priority: 120,
        isActive: () => false,
        onPrev: () => log.add('drawer:prev'),
        onNext: () => log.add('drawer:next'),
      );

      final mgr = PageTurnKeyManager.instance;
      mgr.register(listHandler);
      mgr.register(readerHandler);
      mgr.register(inactiveDrawer);

      expect(mgr.dispatch(isNext: true), isTrue);
      expect(mgr.dispatch(isNext: false), isTrue);
      expect(log, ['reader:next', 'reader:prev']);

      mgr.unregister(readerHandler);
      expect(mgr.dispatch(isNext: true), isTrue);
      expect(log.last, 'list:next');

      mgr.unregister(listHandler);
      mgr.unregister(inactiveDrawer);
      expect(mgr.dispatch(isNext: true), isFalse);
    });

    test('inverts direction when reverseEInkPhysicalKeys is enabled', () {
      appdata.settings['enableEInkMode'] = true;
      appdata.settings['reverseEInkPhysicalKeys'] = true;
      final log = <String>[];
      final handler = PageTurnHandler(
        isActive: () => true,
        onPrev: () => log.add('prev'),
        onNext: () => log.add('next'),
      );
      final mgr = PageTurnKeyManager.instance;
      mgr.register(handler);

      mgr.dispatch(isNext: true);
      mgr.dispatch(isNext: false);
      expect(log, ['prev', 'next']);

      mgr.unregister(handler);
    });
  });

  group('EInkTheme', () {
    tearDown(() {
      appdata.settings['enableEInkMode'] = false;
      appdata.settings['eInkHighContrastTheme'] = true;
    });

    test('applies high-contrast pure white light theme and disables splash', () {
      appdata.settings['enableEInkMode'] = true;
      appdata.settings['eInkHighContrastTheme'] = true;

      final theme = EInkTheme.applyTo(ThemeData.light(), Brightness.light);
      expect(theme.colorScheme.surface, const Color(0xFFFFFFFF));
      expect(theme.colorScheme.onSurface, const Color(0xFF000000));
      expect(theme.splashFactory, NoSplash.splashFactory);
      expect(EInk.animationDuration(const Duration(milliseconds: 200)), Duration.zero);
    });

    test('applies high-contrast pure black dark theme', () {
      appdata.settings['enableEInkMode'] = true;
      appdata.settings['eInkHighContrastTheme'] = true;

      final theme = EInkTheme.applyTo(ThemeData.dark(), Brightness.dark);
      expect(theme.colorScheme.surface, const Color(0xFF000000));
      expect(theme.colorScheme.onSurface, const Color(0xFFFFFFFF));
    });
  });

  group('EInk PageStorage regression', () {
    setUp(() {
      AppTranslation.translations = {'zh_CN': {}, 'zh_TW': {}, 'en_US': {}};
    });

    tearDown(() {
      appdata.settings['enableEInkMode'] = false;
    });

    testWidgets(
      'ComicList in E-Ink mode does not collide with PageStorage Map state',
      (tester) async {
        appdata.settings['enableEInkMode'] = true;
        appdata.settings['showFavoriteStatusOnTile'] = false;
        appdata.settings['showHistoryStatusOnTile'] = false;
        final bucket = PageStorageBucket();
        final comics = List.generate(
          12,
          (i) => Comic(
            'Comic $i',
            '',
            'c$i',
            null,
            null,
            '',
            'test_source',
            null,
            null,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: PageStorage(
              bucket: bucket,
              child: Scaffold(
                body: ComicList(
                  key: const PageStorageKey('network_favorites'),
                  enablePageStorage: true,
                  loadPage: (page) async => Res(comics, subData: 3),
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('1 / 3'), findsOneWidget);
        expect(find.text('Comic 0'), findsOneWidget);

        await tester.tap(find.text('Next Page'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
