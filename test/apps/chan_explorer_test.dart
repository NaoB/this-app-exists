import 'dart:async';
import 'dart:io';

import 'package:android_hello/apps/chan_explorer/catalog_page.dart';
import 'package:android_hello/apps/chan_explorer/chan_api.dart';
import 'package:android_hello/apps/chan_explorer/chan_explorer.dart';
import 'package:android_hello/apps/chan_explorer/chan_session.dart';
import 'package:android_hello/apps/chan_explorer/gallery.dart';
import 'package:android_hello/apps/chan_explorer/models.dart';
import 'package:android_hello/apps/chan_explorer/saved_thread.dart';
import 'package:android_hello/apps/chan_explorer/thread_page.dart';
import 'package:android_hello/apps/chan_explorer/viewer_page.dart';
import 'package:android_hello/harness/background_work.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChanMedia media(int tim, {String ext = '.jpg', String board = 'tst'}) =>
    ChanMedia(
        board: board, tim: tim, ext: ext, width: 100, height: 80, size: 2048);

ChanThread thread(int no, {String title = '', int images = 2}) => ChanThread(
      board: 'tst',
      no: no,
      title: title,
      excerpt: 'Placeholder text $no',
      imageCount: images,
      cover: media(no),
    );

ThreadContent content(int no, List<int> tims, {bool archived = false}) =>
    ThreadContent(
      info: thread(no, title: 'Thread $no', images: tims.length),
      media: [for (final t in tims) media(t)],
      archived: archived,
    );

class FakeApi implements ChanApi {
  List<ChanThread> threads = [];

  /// Threads on the fake 4chan. Absent = 404.
  final contents = <int, ThreadContent>{};
  final deletedFiles = <int>{};
  final failingFiles = <int>{};
  final downloads = <String>[];
  int threadCalls = 0;
  Completer<void>? gate;

  @override
  Future<List<ChanBoard>> boards() async => const [
        ChanBoard(id: 'tst', title: 'Test Pictures', worksafe: true),
        ChanBoard(id: 'adu', title: 'Adult Things', worksafe: false),
      ];

  @override
  Future<List<ChanThread>> catalog(String board) async {
    if (board != 'tst') throw const ChanNotFound();
    return threads;
  }

  @override
  Future<ThreadContent> thread(String board, int no) async {
    threadCalls++;
    return contents[no] ?? (throw const ChanNotFound());
  }

  @override
  Future<void> download(ChanMedia media, File target,
      {bool thumb = false}) async {
    await gate?.future;
    downloads.add('${media.tim}${thumb ? 's' : ''}');
    if (deletedFiles.contains(media.tim)) throw const ChanNotFound();
    if (failingFiles.contains(media.tim)) throw const HttpException('down');
    await target.writeAsBytes(List.filled(thumb ? 10 : 100, 0));
  }
}

class FakeGallery implements Gallery {
  final names = <String>[];
  String? blocked;

  @override
  Future<void> save(File file, {required bool video}) async {
    if (blocked != null) throw GalleryBlocked(blocked!);
    expect(file.existsSync(), isTrue);
    names.add(file.uri.pathSegments.last);
  }
}

void main() {
  late Directory root;
  late FakeApi api;
  late FakeGallery gallery;

  ChanSession newSession() => ChanSession(
        api: api,
        gallery: gallery,
        savedDir: () async => Directory('${root.path}/saved'),
        tempDir: () async => Directory('${root.path}/temp'),
      );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('chan_test');
    api = FakeApi();
    gallery = FakeGallery();
  });

  tearDown(() => root.deleteSync(recursive: true));

  /// Waits until nothing downloads any more.
  Future<void> idle() async {
    for (var i = 0; i < 500; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      if (!backgroundWork.value.contains(ChanSession.appId)) return;
    }
    fail('still working');
  }

  group('parsing', () {
    test('plainText removes HTML and decodes entities', () {
      expect(plainText('a<br>b &amp; <b>c</b> &gt;&#039;d&#x27; &quot;e&quot;'),
          'a b & c >\'d\' "e"');
      expect(plainText('&amp;lt;'), '&lt;');
    });

    test('normalizeBoard accepts what people type', () {
      expect(normalizeBoard(' /WG/ '), 'wg');
      expect(normalizeBoard('3'), '3');
      expect(normalizeBoard(''), isNull);
      expect(normalizeBoard('../x?'), isNull);
    });

    test('catalog counts the first image and keeps textual threads', () {
      final threads = parseCatalog('tst', [
        {
          'threads': [
            {
              'no': 1, 'sub': 'A &amp; B', 'com': 'Hi<br>there', //
              'images': 4, 'tim': 10, 'ext': '.png', 'w': 5, 'h': 6,
            },
            {'no': 2, 'com': 'text only', 'images': 0},
          ],
        },
      ]);
      expect(threads[0].title, 'A & B');
      expect(threads[0].excerpt, 'Hi there');
      expect(threads[0].imageCount, 5);
      expect(threads[0].cover!.url, 'https://i.4cdn.org/tst/10.png');
      expect(threads[1].cover, isNull);
      expect(threads[1].displayTitle, 'text only');
    });

    test('thread keeps only files that can be shown', () {
      final parsed = parseThread('tst', {
        'posts': [
          {'no': 1, 'tim': 10, 'ext': '.jpg', 'archived': 1},
          {'no': 2},
          {'no': 3, 'tim': 11, 'ext': '.webm'},
          {'no': 4, 'tim': 12, 'ext': '.pdf'},
          {'no': 5, 'tim': 13, 'ext': '.jpg', 'filedeleted': 1},
        ],
      });
      expect(parsed.media.map((m) => m.tim), [10, 11]);
      expect(parsed.media.last.isVideo, isTrue);
      expect(parsed.archived, isTrue);
    });

    test('/f/ is hidden', () {
      final boards = parseBoards({
        'boards': [
          {'board': 'f', 'title': 'Flash', 'ws_board': 0},
          {'board': 'wg', 'title': 'Wallpapers', 'ws_board': 1},
        ],
      });
      expect(boards.map((b) => b.id), ['wg']);
    });

    test('decodeSize only reduces huge images, keeping proportions', () {
      expect(decodeSize(1920, 1080), isNull);
      expect(decodeSize(0, 0), isNull);
      final (w, h) = decodeSize(10000, 5000)!;
      expect(w * h, lessThanOrEqualTo(8000000));
      expect(w / h, closeTo(2, 0.01));
      expect(decodeSize(500, 15000)!.$2, 8192);
    });

    test('arrangeThreads sorts and searches', () {
      final list = [
        thread(1, title: 'Cats', images: 3),
        thread(3, title: 'Dogs', images: 1),
        thread(2, title: 'More cats', images: 9),
      ];
      List<int> ids(CatalogSort sort, [String query = '']) => [
            for (final t in arrangeThreads(list, sort: sort, query: query))
              t.no,
          ];
      expect(ids(CatalogSort.active), [1, 3, 2]);
      expect(ids(CatalogSort.newest), [3, 2, 1]);
      expect(ids(CatalogSort.images), [2, 1, 3]);
      expect(ids(CatalogSort.active, 'CATS'), [1, 2]);
    });
  });

  group('saved threads', () {
    test('keep every file and survive a restart', () async {
      final session = newSession();
      await session.save(content(1, [10, 11]));
      expect(session.savedThread('tst/1')!.complete, isTrue);
      expect(session.savedBytes, 220);
      expect(backgroundWork.value, isEmpty);

      final restarted = newSession();
      await restarted.init();
      final saved = restarted.savedThread('tst/1')!;
      expect(saved.complete, isTrue);
      expect(saved.info.title, 'Thread 1');
      expect(restarted.localFile(media(11))!.existsSync(), isTrue);
      expect(restarted.savedBytes, 220);
    });

    test('get new images and keep those deleted on 4chan', () async {
      final session = newSession();
      await session.save(content(1, [10, 11]));
      api.contents[1] = content(1, [11, 12]);
      await session.syncBoard('tst', [thread(1, images: 5)]);
      await idle();
      final saved = session.savedThread('tst/1')!;
      expect(saved.media.map((m) => m.tim), [10, 11, 12]);
      expect(saved.complete, isTrue);
    });

    test('are not fetched again when the catalog shows no change', () async {
      final session = newSession();
      await session.save(content(1, [10, 11]));
      await session.syncBoard('tst', [thread(1, images: 2)]);
      expect(api.threadCalls, 0);
    });

    test('stay when the thread is gone, and stop being checked', () async {
      final session = newSession();
      await session.save(content(1, [10]));
      await session.syncBoard('tst', const []);
      await idle();
      expect(session.savedThread('tst/1')!.status, SavedStatus.gone);
      await session.syncBoard('tst', const []);
      expect(api.threadCalls, 1);

      final restarted = newSession();
      await restarted.init();
      expect(restarted.savedThread('tst/1')!.status, SavedStatus.gone);
    });

    test('resume after an interruption', () async {
      api.failingFiles.add(11);
      final session = newSession();
      await session.save(content(1, [10, 11]));
      expect(session.savedThread('tst/1')!.failed, 1);
      expect(session.savedThread('tst/1')!.complete, isFalse);

      api.failingFiles.clear();
      final restarted = newSession();
      await restarted.init();
      await idle();
      expect(restarted.savedThread('tst/1')!.complete, isTrue);
    });

    test('are complete without files 4chan already deleted', () async {
      api.deletedFiles.add(11);
      final session = newSession();
      await session.save(content(1, [10, 11]));
      final saved = session.savedThread('tst/1')!;
      expect(saved.complete, isTrue);
      expect((saved.savedCount, saved.wantedCount), (1, 1));
    });

    test('deleting removes the files, even while downloading', () async {
      final session = newSession();
      await session.save(content(1, [10]));
      await session.deleteSaved('tst/1');
      expect(Directory('${root.path}/saved').listSync(), isEmpty);

      api.gate = Completer();
      final saving = session.save(content(2, [20, 21]));
      while (session.savedThread('tst/2') == null) {
        await Future<void>.delayed(Duration.zero);
      }
      await session.deleteSaved('tst/2');
      api.gate!.complete();
      await saving;
      expect(session.saved, isEmpty);
      expect(Directory('${root.path}/saved').listSync(), isEmpty);
    });
  });

  group('gallery', () {
    test('download all reports progress and remembers files', () async {
      final session = newSession();
      api.failingFiles.add(12);
      final files = [media(10), media(11, ext: '.webm'), media(12)];
      await session.downloadAll('tst/1', files);
      final job = session.galleryJob('tst/1')!;
      expect((job.done, job.failed, job.finished), (2, 1, true));
      expect(gallery.names, unorderedEquals(['tst_10.jpg', 'tst_11.webm']));
      expect(Directory('${root.path}/temp').listSync(), isEmpty);

      final restarted = newSession();
      await restarted.init();
      expect(files.map(restarted.inGallery), [true, true, false]);
    });

    test('uses the saved copy when there is one', () async {
      final session = newSession();
      await session.save(content(1, [10]));
      api.downloads.clear();
      await session.downloadToGallery(media(10));
      expect(api.downloads, isEmpty);
      expect(gallery.names, ['tst_10.jpg']);
    });

    test('stops when permission is refused', () async {
      gallery.blocked = 'No permission';
      final session = newSession();
      await session.downloadAll('tst/1', [for (var i = 0; i < 20; i++) media(i)]);
      expect(session.galleryJob('tst/1')!.error, 'No permission');
      expect(api.downloads.length, lessThanOrEqualTo(3));
    });

    test('can be cancelled', () async {
      final session = newSession();
      await session.init();
      api.gate = Completer();
      final all =
          session.downloadAll('tst/1', [for (var i = 0; i < 20; i++) media(i)]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      session.clearGalleryJob('tst/1');
      api.gate!.complete();
      await all;
      expect(session.galleryJob('tst/1'), isNull);
      expect(gallery.names.length, lessThanOrEqualTo(3));
    });
  });

  group('pages', () {
    /// Lets real file access and the page's animations progress.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<ChanSession> open(WidgetTester tester) async {
      api.threads = [
        thread(1, title: 'Cats'),
        thread(2, title: 'Dogs'),
      ];
      api.contents[1] = content(1, [10, 11, 12]);
      final session = newSession();
      await tester.pumpWidget(MaterialApp(home: BoardsPage(session: session)));
      await settle(tester);
      return session;
    }

    testWidgets('adult boards are hidden until switched on', (tester) async {
      await open(tester);
      expect(find.text('Test Pictures'), findsOneWidget);
      expect(find.text('Adult Things'), findsNothing);
      await tester.tap(find.byType(Switch));
      await settle(tester);
      expect(find.text('Adult Things'), findsOneWidget);
    });

    testWidgets('an unknown typed board says so', (tester) async {
      await open(tester);
      await tester.enterText(find.byType(TextField), '/zzz/');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await settle(tester);
      expect(find.text('There is no board called /zzz/.'), findsOneWidget);
    });

    testWidgets('board, catalog, thread, fullscreen, swipe, download',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('Test Pictures'));
      await settle(tester);
      expect(find.text('Dogs'), findsOneWidget);

      await tester.tap(find.text('Cats'));
      await settle(tester);
      expect(find.textContaining('3 images'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Image').first);
      await settle(tester);
      expect(find.byType(ViewerPage), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);

      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1500);
      await settle(tester);
      expect(find.text('2 / 3'), findsOneWidget);

      await tester.tap(find.byTooltip('Download'));
      await settle(tester);
      expect(gallery.names, ['tst_11.jpg']);
      expect(find.byIcon(Icons.download_done), findsOneWidget);
    });

    testWidgets('a zoomed image is dragged, not swiped', (tester) async {
      final session = await open(tester);
      await tester.pumpWidget(MaterialApp(
        home: ViewerPage(
          session: session,
          media: [media(10), media(11)],
          initialIndex: 0,
        ),
      ));
      await settle(tester);
      final center = tester.getCenter(find.byType(PageView));
      await tester.tapAt(center + const Offset(0, 200));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(center + const Offset(0, 200));
      await settle(tester);
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1500);
      await settle(tester);
      expect(find.text('1 / 2'), findsOneWidget);
    });

    testWidgets('pinching zooms even when fingers move sideways first',
        (tester) async {
      final session = await open(tester);
      await tester.pumpWidget(MaterialApp(
        home: ViewerPage(
          session: session,
          media: [media(10), media(11)],
          initialIndex: 0,
        ),
      ));
      await settle(tester);
      final center = tester.getCenter(find.byType(PageView));
      final a = await tester.startGesture(center - const Offset(30, 0));
      final b = await tester.startGesture(center + const Offset(30, 0));
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await a.moveBy(const Offset(-15, 0));
        await b.moveBy(const Offset(15, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await settle(tester);
      final viewer =
          tester.widget<InteractiveViewer>(find.byType(InteractiveViewer).first);
      expect(viewer.transformationController!.value.getMaxScaleOnAxis(),
          greaterThan(1.5));
      expect(find.text('1 / 2'), findsOneWidget);
    });

    testWidgets('a saved thread stays on top after 4chan drops it',
        (tester) async {
      final session = await open(tester);
      await tester.runAsync(() => session.save(api.contents[1]!));
      api.threads = [thread(2, title: 'Dogs')];
      api.contents.clear();
      await settle(tester);
      expect(find.text('Saved threads'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Test Pictures'), 100,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Test Pictures'));
      await settle(tester);
      expect(find.text('Gone from 4chan'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Thread 1')).dy,
          lessThan(tester.getTopLeft(find.text('Dogs')).dy));

      await tester.tap(find.text('Thread 1'));
      await settle(tester);
      expect(find.textContaining('gone from 4chan'), findsOneWidget);
      expect(find.bySemanticsLabel('Image'), findsNWidgets(3));

      await tester.tap(find.byTooltip('Delete saved thread'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await settle(tester);
      expect(find.byType(ThreadPage), findsNothing);
      expect(session.saved, isEmpty);
    });

    testWidgets('download all asks first, then skips known files',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('Test Pictures'));
      await settle(tester);
      await tester.tap(find.text('Cats'));
      await settle(tester);
      await tester.tap(find.byTooltip('Download all'));
      await settle(tester);
      expect(gallery.names, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Download'));
      await settle(tester);
      expect(gallery.names, hasLength(3));
      expect(find.text('Downloaded 3 images'), findsOneWidget);

      await tester.tap(find.byTooltip('Download all'));
      await settle(tester);
      expect(find.text('You already downloaded all of these.'), findsOneWidget);
      expect(gallery.names, hasLength(3));
    });

    testWidgets('large text does not overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final session = await open(tester);
      await tester.runAsync(() => session.save(api.contents[1]!));
      await settle(tester);
      Navigator.of(tester.element(find.byType(BoardsPage))).push(
          MaterialPageRoute<void>(
              builder: (_) => CatalogPage(session: session, board: 'tst')));
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
