import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record_everything/artwork_backdrop.dart';
import 'package:record_everything/artwork_detail_page.dart';
import 'package:record_everything/library.dart';

Future<Uint8List> solidImage(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const Color(0xff477a8a), ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  testWidgets(
    'artwork fills the viewport, stays fixed on scroll and follows phone rotation',
    (tester) async {
      final portrait = (await tester.runAsync(() => solidImage(60, 90)))!;
      final landscape = (await tester.runAsync(() => solidImage(120, 60)))!;
      const phone = Size(390, 844),
          rotated = Size(844, 390),
          desktop = Size(1100, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final background = find.byKey(const ValueKey('detail-backdrop'));

      Future<void> show(
        Size size, {
        required bool mobile,
        Medium medium = Medium.screen,
        Uint8List? cover,
        ImageProvider? backdrop,
      }) async {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            home: ArtworkDetailPage(
              medium: medium,
              title: '海边',
              pageTitle: '电影详情',
              mobile: mobile,
              cover: cover,
              backdrop: backdrop,
              actions: const [],
              content: (_) => [
                SliverList.builder(
                  itemCount: 40,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 72, child: Text('记录 $i')),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> expectBackground(Size viewport, {required bool tall}) async {
        for (var i = 0; i < 100; i++) {
          final frame = tester
              .widgetList<RawImage>(background)
              .firstOrNull
              ?.image;
          if (frame != null && (frame.height > frame.width) == tall) break;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        final image = tester.widget<RawImage>(background).image!;
        expect(image.height > image.width, tall);
        expect(tester.getRect(background), Offset.zero & viewport);
      }

      await show(
        phone,
        mobile: true,
        cover: portrait,
        backdrop: MemoryImage(landscape),
      );
      await expectBackground(phone, tall: true);
      final overlay = find.descendant(
        of: find.byType(ArtworkBackdrop),
        matching: find.byType(DecoratedBox),
      );
      Color sampledShade() {
        final box =
            tester.widget<DecoratedBox>(overlay).decoration as BoxDecoration;
        return (box.gradient! as LinearGradient).colors.last;
      }

      for (var i = 0; i < 100 && sampledShade().b == 0; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(sampledShade().b, greaterThan(sampledShade().r));
      expect(
        Theme.of(tester.element(find.text('记录 0'))).brightness,
        Brightness.dark,
      );
      final before = tester.getTopLeft(find.text('记录 0')).dy;
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('记录 0')).dy, lessThan(before));
      await expectBackground(phone, tall: true);

      tester.view.physicalSize = rotated;
      await tester.pumpAndSettle();
      await expectBackground(rotated, tall: false);
      await show(
        desktop,
        mobile: false,
        cover: portrait,
        backdrop: MemoryImage(landscape),
      );
      await expectBackground(desktop, tall: false);
      await show(
        phone,
        mobile: true,
        cover: null,
        backdrop: MemoryImage(landscape),
      );
      await expectBackground(phone, tall: false);
      await show(
        desktop,
        mobile: false,
        cover: landscape,
        backdrop: MemoryImage(Uint8List(3)),
      );
      await expectBackground(desktop, tall: false);
      await show(desktop, mobile: false, cover: portrait);
      await expectBackground(desktop, tall: true);
      await show(desktop, mobile: false, medium: Medium.book, cover: portrait);
      await expectBackground(desktop, tall: true);
      await show(desktop, mobile: false, medium: Medium.book);
      expect(background, findsNothing);
      expect(find.text('海边'), findsOneWidget);
      await show(desktop, mobile: false, medium: Medium.game, cover: portrait);
      await expectBackground(desktop, tall: true);
      final headerCover = find.byWidgetPredicate(
        (w) => w is RawImage && w.fit == BoxFit.contain,
      );
      expect(headerCover, findsOneWidget);
      final square = (await tester.runAsync(() => solidImage(80, 80)))!;
      for (final size in [phone, rotated]) {
        await show(size, mobile: true, medium: Medium.game, cover: square);
        await expectBackground(size, tall: false);
        expect(tester.widget<RawImage>(background).image!.width, 80);
      }
      await show(desktop, mobile: false, medium: Medium.game);
      final fallback = find.byWidgetPredicate(
        (w) =>
            w is Image && w.image == const AssetImage('assets/art/game.webp'),
      );
      expect(tester.getRect(fallback), Offset.zero & desktop);
      expect(tester.takeException(), isNull);
    },
  );
}
