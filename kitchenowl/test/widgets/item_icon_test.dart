import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/item_icons.dart';
import 'package:kitchenowl/models/item.dart';
import 'package:kitchenowl/services/api/api_service.dart';
import 'package:kitchenowl/widgets/item_icon.dart';

void main() {
  test('bundled keys keep the same glyph, unknown keys have no icon', () {
    final icon = buildItemIcon(Item(name: 'Apple', icon: 'apple')) as Icon;
    expect(icon.icon, ItemIcons.apple);
    expect(buildItemIcon(Item(name: 'Apple', icon: 'unknown')), isNull);
    expect(buildItemIcon(Item(name: 'Apple')), isNull);
  });

  testWidgets('a cached household image renders without a network request',
      (tester) async {
    const custom =
        HouseholdItemIcon(id: 8, name: 'Fruit', filename: 'fruit.png');
    final provider = CachedNetworkImageProvider(
      '${ApiService.getInstance().baseUrl}/upload/fruit.png',
    );
    final pixels = (24 * tester.view.devicePixelRatio).ceil();
    final key = await ResizeImage(provider,
            width: pixels, height: pixels, policy: ResizeImagePolicy.fit)
        .obtainKey(ImageConfiguration.empty);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(Colors.green, ui.BlendMode.src);
    final picture = recorder.endRecording();
    final bitmap = picture.toImageSync(1, 1);
    picture.dispose();
    PaintingBinding.instance.imageCache.putIfAbsent(
      key,
      () =>
          OneFrameImageStreamCompleter(Future.value(ImageInfo(image: bitmap))),
    );
    addTearDown(() => PaintingBinding.instance.imageCache.evict(key));

    await tester.pumpWidget(buildItemIcon(
      Item(name: 'Apple', icon: 'apple', customIcon: custom),
    )!);
    await tester.pump();
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    expect(find.byIcon(ItemIcons.apple), findsNothing);
  });

  testWidgets('household image uses authenticated upload and bundled fallback',
      (tester) async {
    const custom =
        HouseholdItemIcon(id: 8, name: 'Fruit', filename: 'fruit.png');
    final api = ApiService.getInstance();
    final provider =
        CachedNetworkImageProvider('${api.baseUrl}/upload/fruit.png');
    final pixels = (42 * tester.view.devicePixelRatio).ceil();
    final key = await ResizeImage(provider,
            width: pixels, height: pixels, policy: ResizeImagePolicy.fit)
        .obtainKey(ImageConfiguration.empty);
    final frame = Completer<ImageInfo>();
    PaintingBinding.instance.imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(frame.future),
    );
    addTearDown(() => PaintingBinding.instance.imageCache.evict(key));

    await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: IconTheme(
          data: const IconThemeData(size: 42),
          child: buildItemIcon(
              Item(name: 'Apple', icon: 'apple', customIcon: custom))!,
        )));

    final image = tester.widget<Image>(find.byType(Image));
    final resized = image.image as ResizeImage;
    expect(resized.policy, ResizeImagePolicy.fit);
    expect(resized.width, pixels);
    expect(resized.height, pixels);
    expect(resized.imageProvider, provider);
    expect((resized.imageProvider as CachedNetworkImageProvider).headers,
        same(api.headers));
    expect(image.width, 42);
    expect(image.height, 42);
    frame.completeError(StateError('offline'));
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(ItemIcons.apple), findsOneWidget);
  });
}
