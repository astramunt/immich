import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/timeline.model.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/presentation/widgets/timeline/timeline_filters_sheet.widget.dart';

import '../widget_tester_extensions.dart';

void main() {
  testWidgets('applies combined album options and can restore the full album in Spanish', (tester) async {
    var view = defaultTimelineView;
    await tester.pumpConsumerWidget(
      Builder(
        builder: (context) => TextButton(
          child: const Text('Abrir'),
          onPressed: () async {
            view =
                await showModalBottomSheet<TimelineViewOptions>(
                  context: context,
                  isScrollControlled: true,
                  builder: (context) =>
                      TimelineFiltersSheet(initial: view, recentlyAddedLabel: context.t.album_recent_additions_first),
                ) ??
                view;
          },
        ),
      ),
      locale: const Locale('es'),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Abrir');
    await tap('Agregados recientemente a este álbum primero');
    await tap('Solo favoritos');
    await tap('Vídeos');
    await tap('Hecho');
    expect(view, (recentlyAdded: true, favoritesOnly: true, mediaType: AssetType.video));
    await tap('Abrir');
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Vídeos')).selected, isTrue);
    await tap('Todos');
    await tap('Solo favoritos');
    await tap('Agregados recientemente a este álbum primero');
    await tap('Hecho');
    expect(view, defaultTimelineView);
  });
}
