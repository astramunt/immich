import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/models/config/app_config.dart';
import 'package:immich_mobile/domain/models/config/viewer_config.dart';
import 'package:immich_mobile/presentation/widgets/asset_viewer/video_side_seek_bars.widget.dart';
import 'package:immich_mobile/presentation/widgets/asset_viewer/video_zone_frames.widget.dart';
import 'package:immich_mobile/presentation/widgets/asset_viewer/viewer_bottom_app_bar.widget.dart';
import 'package:immich_mobile/providers/asset_viewer/asset_viewer.provider.dart';
import 'package:immich_mobile/providers/asset_viewer/video_player_provider.dart';
import 'package:immich_mobile/providers/infrastructure/settings.provider.dart';
import 'package:immich_mobile/services/gcast.service.dart';
import 'package:immich_mobile/widgets/asset_viewer/video_controls.dart';

import '../../../service.mocks.dart';
import '../../../unit/factories/remote_asset_factory.dart';
import '../../../widget_tester_extensions.dart';

final _video = RemoteAssetFactory.create(type: .video);

class _Viewer extends AssetViewerStateNotifier {
  @override
  AssetViewerState build() => AssetViewerState(currentAsset: _video);
}

class _Player extends VideoPlayerNotifier {
  int holds = 0;
  int releases = 0;
  final frameSteps = <bool>[];

  void setLoadedPosition() =>
      state = state.copyWith(duration: const Duration(seconds: 100), position: const Duration(seconds: 25));

  @override
  void seekTo(Duration position) => state = state.copyWith(position: position);

  @override
  void hold() => holds++;

  @override
  void release() => releases++;

  @override
  Future<bool> stepFrame({required bool forward}) async {
    frameSteps.add(forward);
    return true;
  }
}

void main() {
  for (final enabled in [false, true]) {
    testWidgets('iOS frame controls follow the viewer setting ($enabled)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(
        'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
        (_) async => const StandardMessageCodec().encodeMessage([null]),
      );
      final player = _Player()..setLoadedPosition();
      var backgroundTaps = 0;
      await tester.pumpConsumerWidget(
        Scaffold(
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => backgroundTaps++,
            child: VideoControls(videoPlayerName: _video.id),
          ),
        ),
        overrides: [
          appConfigProvider.overrideWithValue(AppConfig(viewer: ViewerConfig(showVideoFrameControls: enabled))),
          assetViewerProvider.overrideWith(_Viewer.new),
          videoPlayerProvider(_video.id).overrideWith((_) => player),
          gCastServiceProvider.overrideWithValue(MockGCastService()),
        ],
      );
      final previous = find.byTooltip('Previous frame');
      final next = find.byTooltip('Next frame');
      if (!enabled) {
        expect(previous, findsNothing);
        expect(next, findsNothing);
        return;
      }
      expect(previous, findsNWidgets(2));
      expect(next, findsNWidgets(2));
      final play = tester.getRect(find.byType(IconButton).first);
      final timer = tester.getRect(find.text('00:25 / 01:40'));
      final slider = tester.getRect(find.byType(Slider));
      final leftBack = tester.getRect(previous.first);
      final leftForward = tester.getRect(next.first);
      final rightBack = tester.getRect(previous.last);
      final rightForward = tester.getRect(next.last);

      expect(leftBack.left, play.right);
      expect(leftForward.left, leftBack.right);
      expect(rightBack.left, greaterThan(leftForward.right));
      expect(rightForward.left, rightBack.right);
      expect(rightForward.right, timer.left);
      for (final button in [leftBack, leftForward, rightBack, rightForward]) {
        expect(button.size, const Size(52, 56));
        expect(button.center.dy, play.center.dy);
        expect(button.bottom, lessThanOrEqualTo(slider.top));
      }
      await tester.tapAt(leftBack.topLeft + const Offset(2, 2));
      await tester.tapAt(leftForward.bottomRight - const Offset(2, 2));
      await tester.tapAt(rightBack.bottomLeft + const Offset(2, -2));
      await tester.tapAt(rightForward.topRight + const Offset(-2, 2));
      expect(player.frameSteps, [false, true, false, true]);
      expect(backgroundTaps, 0);
      await tester.tapAt(Offset(rightBack.center.dx, rightBack.bottom + 1));
      expect(backgroundTaps, 1);
      expect(player.frameSteps, hasLength(4));
    }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
  }

  for (final size in const [Size(390, 844), Size(844, 390)]) {
    testWidgets('both edges track and seek the same timeline at $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(
        'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
        (_) async => const StandardMessageCodec().encodeMessage([null]),
      );
      final config = size.height > size.width
          ? const ViewerConfig(seekBarWidth: 68.25, seekBarHeight: 333.5, showVideoZoneFrames: true)
          : const ViewerConfig();
      final player = _Player();
      var viewerTaps = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appConfigProvider.overrideWithValue(AppConfig(viewer: config)),
            assetViewerProvider.overrideWith(_Viewer.new),
            videoPlayerProvider(_video.id).overrideWith((_) => player),
            gCastServiceProvider.overrideWithValue(MockGCastService()),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                extendBody: true,
                extendBodyBehindAppBar: true,
                appBar: AppBar(),
                bottomNavigationBar: ViewerControlsVisibility(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [VideoControls(videoPlayerName: _video.id)],
                  ),
                ),
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => viewerTaps++),
                    const VideoSideSeekBars(),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final sliders = find.byType(Slider);
      expect(sliders, findsNWidgets(3));
      expect(tester.widgetList<Slider>(sliders).every((s) => s.onChanged == null), isTrue);
      player.setLoadedPosition();
      await tester.pump();
      expect(tester.widgetList<Slider>(sliders).map((s) => s.value), everyElement(25000000.0));

      final sides = find.descendant(of: find.byType(VideoSideSeekBars), matching: sliders);
      final centers = [tester.getCenter(sides.first), tester.getCenter(sides.last)];
      final halfWidth = config.seekBarWidth / 2;
      expect(centers.map((p) => p.dx), unorderedEquals([halfWidth, size.width - halfWidth]));
      expect(find.byType(VideoZoneFrame), findsNWidgets(config.showVideoZoneFrames ? 2 : 0));
      if (config.showVideoZoneFrames) {
        expect(tester.getSize(sides.first).width, config.seekBarHeight);
        expect(tester.getSize(find.byType(VideoZoneFrame).first), Size(config.seekBarWidth, config.seekBarHeight));
      }
      for (final center in centers) {
        final gesture = await tester.startGesture(center + const Offset(0, 80));
        await tester.pump(const Duration(milliseconds: 200));
        final start = player.state.position;
        await gesture.moveBy(const Offset(0, -160));
        await tester.pump();
        expect(player.state.position, greaterThan(start));
        final later = player.state.position;
        await gesture.moveBy(const Offset(0, 60));
        await tester.pump();
        expect(player.state.position, lessThan(later));
        await gesture.up();
        await tester.pump();
        expect(
          tester.widgetList<Slider>(sliders).map((s) => s.value),
          everyElement(player.state.position.inMicroseconds.toDouble()),
        );
      }
      expect(player.holds, 2);
      expect(player.releases, 2);
      expect(viewerTaps, 0);
      await tester.tapAt(size.center(Offset.zero));
      expect(viewerTaps, 1);

      final ref = ProviderScope.containerOf(tester.element(find.byType(VideoSideSeekBars)));
      ref.read(assetViewerProvider.notifier).setControls(false);
      await tester.pumpAndSettle();
      await tester.tapAt(centers.first);
      expect(viewerTaps, 2);
      ref.read(assetViewerProvider.notifier).setShowingDetails(true);
      await tester.pumpAndSettle();
      expect(sides, findsNothing);
      ref.read(assetViewerProvider.notifier).setShowingDetails(false);
      await tester.pumpAndSettle();
      expect(sides.hitTestable(), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
