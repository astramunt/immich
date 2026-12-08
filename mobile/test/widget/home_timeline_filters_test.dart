import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/timeline.model.dart';
import 'package:immich_mobile/domain/services/feature_message.service.dart';
import 'package:immich_mobile/domain/services/timeline.service.dart';
import 'package:immich_mobile/presentation/pages/dev/main_timeline.page.dart';
import 'package:immich_mobile/providers/feature_message.provider.dart';
import 'package:immich_mobile/providers/infrastructure/memory.provider.dart';
import 'package:immich_mobile/providers/infrastructure/readonly_mode.provider.dart';
import 'package:immich_mobile/providers/infrastructure/timeline.provider.dart';
import 'package:immich_mobile/services/download.service.dart';
import 'package:mocktail/mocktail.dart';

import '../unit/presentation/presentation_context.dart';
import '../widget_tester_extensions.dart';

class _HomeTimelineFactory extends Fake implements TimelineFactory {
  TimelineViewOptions view = defaultTimelineView;

  @override
  TimelineService main(List<String> timelineUsers, {TimelineViewOptions options = defaultTimelineView}) {
    view = options;
    return TimelineService((
      origin: TimelineOrigin.main,
      assetSource: (_, _) async => [],
      bucketSource: () => Stream.value([]),
    ));
  }
}

class _ReadOnlyMode extends ReadOnlyModeNotifier {
  @override
  bool build() => true;
}

class _FeatureMessages extends Mock implements FeatureMessageService {}

class _Downloads extends Mock implements DownloadService {}

void main() {
  late PresentationContext context;
  setUp(() async => context = await PresentationContext.create());
  tearDown(() => context.dispose());

  testWidgets('applies filters from the home toolbar and restores the unfiltered timeline', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final factory = _HomeTimelineFactory();
    final messages = _FeatureMessages();
    when(messages.shouldShow).thenReturn(false);
    final router = RootStackRouter.build(
      routes: [AutoRoute(initial: true, page: PageInfo('Home', builder: (_) => const MainTimelinePage()))],
    );
    await tester.pumpConsumerWidget(
      Router.withConfig(config: router.config()),
      locale: const Locale('es'),
      overrides: [
        ...context.overrides,
        timelineFactoryProvider.overrideWithValue(factory),
        timelineUsersProvider.overrideWith((_) => Stream.value([context.currentUser.id])),
        memoryLaneProvider.overrideWith((_) async => []),
        featureMessageServiceProvider.overrideWithValue(messages),
        readonlyModeProvider.overrideWith(_ReadOnlyMode.new),
        downloadServiceProvider.overrideWithValue(_Downloads()),
      ],
    );

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final open = find.byTooltip('Filtros');
    TimelineService displayedTimeline() =>
        ProviderScope.containerOf(tester.element(open), listen: false).read(timelineServiceProvider);
    final allItems = displayedTimeline();
    final recent = find.text('Mostrar primero lo último que se subió a Immich');
    await tap(open);
    await tap(recent);
    await tap(find.text('Solo favoritos'));
    await tap(find.text('Vídeos'));
    await tap(find.text('Hecho'));
    expect(displayedTimeline(), isNot(same(allItems)));
    expect(factory.view, (recentlyAdded: true, favoritesOnly: true, mediaType: AssetType.video));
    expect(find.text('Sin resultados'), findsOneWidget);

    await tap(open);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Vídeos')).selected, isTrue);
    await tap(recent);
    await tap(find.text('Solo favoritos'));
    await tap(find.text('Todos'));
    await tap(find.text('Hecho'));
    expect(find.text('Sin resultados'), findsNothing);
    expect(displayedTimeline(), same(allItems));
  });
}
