import 'package:flutter/material.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/timeline.model.dart';
import 'package:immich_mobile/generated/translations.g.dart';

class AlbumFiltersSheet extends StatefulWidget {
  const AlbumFiltersSheet({super.key, required this.initial});

  final AlbumViewOptions initial;

  @override
  State<AlbumFiltersSheet> createState() => _AlbumFiltersSheetState();
}

class _AlbumFiltersSheetState extends State<AlbumFiltersSheet> {
  late bool recentlyAdded = widget.initial.recentlyAdded;
  late bool favoritesOnly = widget.initial.favoritesOnly;
  late AssetType? mediaType = widget.initial.mediaType;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.filters, style: Theme.of(context).textTheme.titleLarge),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(t.album_recent_additions_first),
              value: recentlyAdded,
              onChanged: (value) => setState(() => recentlyAdded = value),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(t.only_favorites),
              value: favoritesOnly,
              onChanged: (value) => setState(() => favoritesOnly = value),
            ),
            Text(t.media_type, style: Theme.of(context).textTheme.titleSmall),
            Wrap(
              spacing: 8,
              children: [
                for (final (type, label) in [(null, t.all), (AssetType.image, t.photos), (AssetType.video, t.videos)])
                  ChoiceChip(
                    label: Text(label),
                    selected: mediaType == type,
                    onSelected: (_) => setState(() => mediaType = type),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(context, (
                recentlyAdded: recentlyAdded,
                favoritesOnly: favoritesOnly,
                mediaType: mediaType,
              )),
              child: Text(t.done),
            ),
          ],
        ),
      ),
    );
  }
}
