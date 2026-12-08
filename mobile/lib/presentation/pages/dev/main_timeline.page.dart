import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/models/timeline.model.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/presentation/widgets/feature_message/feature_message_dialog.widget.dart';
import 'package:immich_mobile/presentation/widgets/memory/memory_lane.widget.dart';
import 'package:immich_mobile/presentation/widgets/timeline/timeline.widget.dart';
import 'package:immich_mobile/presentation/widgets/timeline/timeline_filters_sheet.widget.dart';
import 'package:immich_mobile/providers/feature_message.provider.dart';
import 'package:immich_mobile/providers/infrastructure/memory.provider.dart';
import 'package:immich_mobile/providers/infrastructure/timeline.provider.dart';
import 'package:immich_mobile/widgets/common/immich_sliver_app_bar.dart';

@RoutePage()
class MainTimelinePage extends ConsumerStatefulWidget {
  const MainTimelinePage({super.key});

  @override
  ConsumerState<MainTimelinePage> createState() => _MainTimelinePageState();
}

class _MainTimelinePageState extends ConsumerState<MainTimelinePage> {
  TimelineViewOptions _view = defaultTimelineView;

  Future<void> _showFilters() async {
    final view = await showModalBottomSheet<TimelineViewOptions>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) =>
          TimelineFiltersSheet(initial: _view, recentlyAddedLabel: context.t.timeline_recent_uploads_first),
    );
    if (mounted && view != null && view != _view) {
      setState(() => _view = view);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      final service = ref.read(featureMessageServiceProvider);
      if (!service.shouldShow()) {
        return;
      }

      await service.markSeen();
      if (!mounted) {
        return;
      }

      await showFeatureMessageDialog(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final showMemories = _view == defaultTimelineView;
    final hasMemories =
        showMemories && ref.watch(memoryLaneProvider.select((state) => state.value?.isNotEmpty ?? false));
    final timeline = Timeline(
      groupBy: _view.recentlyAdded ? GroupAssetsBy.none : null,
      emptyMessage: _view.favoritesOnly || _view.mediaType != null ? context.t.no_results : null,
      appBar: ImmichSliverAppBar(
        snap: false,
        actions: [
          IconButton(
            tooltip: context.t.filters,
            onPressed: _showFilters,
            icon: Badge(isLabelVisible: _view != defaultTimelineView, child: const Icon(Icons.tune)),
          ),
        ],
      ),
      topSliverWidget: showMemories ? const SliverToBoxAdapter(child: MemoryLane()) : null,
      topSliverWidgetHeight: hasMemories ? 200 : 0,
      showStorageIndicator: true,
    );
    if (_view == defaultTimelineView) {
      return timeline;
    }
    return ProviderScope(
      key: ValueKey(_view),
      overrides: [
        timelineServiceProvider.overrideWith((ref) {
          final users = ref.watch(timelineUsersProvider).valueOrNull ?? [];
          final service = ref.watch(timelineFactoryProvider).main(users, options: _view);
          ref.onDispose(service.dispose);
          return service;
        }),
      ],
      child: timeline,
    );
  }
}
