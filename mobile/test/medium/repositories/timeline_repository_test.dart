import 'package:flutter_test/flutter_test.dart';
import 'package:immich_mobile/domain/models/asset/base_asset.model.dart';
import 'package:immich_mobile/domain/models/sync_event.model.dart';
import 'package:immich_mobile/domain/models/timeline.model.dart';
import 'package:immich_mobile/infrastructure/repositories/sync_stream.repository.dart';
import 'package:immich_mobile/infrastructure/repositories/timeline.repository.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:openapi/api.dart' as api;

import '../repository_context.dart';

void main() {
  late MediumRepositoryContext ctx;
  late TimelineRepository sut;

  setUpAll(() async {
    await initializeDateFormatting();
  });

  setUp(() {
    ctx = MediumRepositoryContext();
    sut = TimelineRepository(ctx.db);
  });

  tearDown(() async {
    await ctx.dispose();
  });

  group('home timeline filters', () {
    test('orders by upload even when capture order is reversed, with device-only assets last', () async {
      final user = await ctx.newUser();
      final olderPhoto = await ctx.newRemoteAsset(
        ownerId: user.id,
        createdAt: DateTime.utc(2010),
        uploadedAt: DateTime.utc(2026, 3),
      );
      final newerPhoto = await ctx.newRemoteAsset(
        ownerId: user.id,
        createdAt: DateTime.utc(2025),
        uploadedAt: DateTime.utc(2026, 2),
      );
      final album = await ctx.newLocalAlbum(backupSelection: .selected);
      final device = await ctx.newLocalAsset(createdAt: DateTime.utc(2026));
      final copy = await ctx.newLocalAsset(checksum: olderPhoto.checksum);
      for (final asset in [device, copy]) {
        await ctx.newLocalAlbumAsset(albumId: album.id, assetId: asset.id);
      }

      final home = sut.main([user.id], .day, options: (recentlyAdded: true, favoritesOnly: false, mediaType: null));
      expect(await home.bucketSource().first, [const Bucket(assetCount: 3)]);
      final first = (await home.assetSource(0, 1)).single;
      expect(first.id, olderPhoto.id);
      expect(first.localId, copy.id);
      expect((await home.assetSource(1, 2)).map((a) => a.id), [newerPhoto.id, device.id]);
      final byCapture = sut.main([user.id], .day);
      expect((await byCapture.assetSource(0, 3)).map((a) => a.id), [device.id, newerPhoto.id, olderPhoto.id]);
    });

    test('combines personal favorites and type within the visible home library', () async {
      final user = await ctx.newUser();
      final partner = await ctx.newUser();
      await ctx.newAuthUser(id: user.id);
      final mine = await ctx.newRemoteAsset(ownerId: user.id, type: .video, isFavorite: true);
      final photo = await ctx.newRemoteAsset(ownerId: user.id, isFavorite: true);
      final shared = await ctx.newRemoteAsset(ownerId: partner.id, type: .video, isFavorite: true);
      final album = await ctx.newLocalAlbum(backupSelection: .selected);
      final local = await ctx.newLocalAsset(type: .video, isFavorite: true);
      await ctx.newLocalAlbumAsset(albumId: album.id, assetId: local.id);
      await ctx.newRemoteAsset(ownerId: user.id, type: .video, visibility: .archive, isFavorite: true);
      await ctx.newRemoteAsset(ownerId: user.id, type: .video, deletedAt: DateTime.utc(2026), isFavorite: true);
      await ctx.newLocalAsset(type: .video, isFavorite: true);

      for (final (mediaType, favoritesOnly, ids) in [
        (AssetType.video, true, [mine.id, local.id]),
        (AssetType.video, false, [mine.id, local.id, shared.id]),
        (AssetType.image, true, [photo.id]),
        (null, true, [mine.id, local.id, photo.id]),
      ]) {
        for (final recentlyAdded in [false, true]) {
          final home = sut.main(
            [user.id, partner.id],
            .month,
            options: (recentlyAdded: recentlyAdded, favoritesOnly: favoritesOnly, mediaType: mediaType),
          );
          expect((await home.bucketSource().first).fold(0, (n, b) => n + b.assetCount), ids.length);
          expect((await home.assetSource(0, 20)).map((a) => a.id), unorderedEquals(ids));
        }
      }
    });
  });

  group('remoteAlbum assets', () {
    test('no duplicate assets when identical checksum appears in multiple local asset rows', () async {
      // Regression check for #23273: a LEFT OUTER JOIN on checksum would fan out and create duplicates
      // happens when same photo exists in multiple albums on device
      final user = await ctx.newUser();
      const checksum = 'yolo';
      final album = await ctx.newRemoteAlbum(ownerId: user.id);
      final remoteAsset = await ctx.newRemoteAsset(ownerId: user.id, checksum: checksum);
      await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: remoteAsset.id);

      final localAsset1 = await ctx.newLocalAsset(checksum: checksum);
      final localAsset2 = await ctx.newLocalAsset(checksum: checksum);

      final query = sut.remoteAlbum(album.id, .day);

      final buckets = await query.bucketSource().first;
      expect(buckets, hasLength(1));
      expect(buckets.single.assetCount, 1);

      final assets = await query.assetSource(0, 10);
      expect(assets, hasLength(1));
      expect((assets.first as RemoteAsset).id, remoteAsset.id);
      expect([localAsset1.id, localAsset2.id], contains((assets.first as RemoteAsset).localId));
    });

    test('replays album membership times, including shared album backfill, independently of capture dates', () async {
      final user = await ctx.newUser();
      final album = await ctx.newRemoteAlbum(ownerId: user.id, order: .asc);
      final otherAlbum = await ctx.newRemoteAlbum(ownerId: user.id);
      final photo = await ctx.newRemoteAsset(ownerId: user.id, createdAt: DateTime.utc(2010));
      final video = await ctx.newRemoteAsset(ownerId: user.id, type: .video, createdAt: DateTime.utc(2026));
      final sync = SyncStreamRepository(ctx.db);
      const earlier = '016f5e66-e800-7000-8000-000000000000';
      const later = '019b76da-a800-7000-8000-000000000000';
      for (final (albumId, photoTime, videoTime) in [(album.id, later, earlier), (otherAlbum.id, earlier, later)]) {
        await ctx.newRemoteAlbumAsset(albumId: albumId, assetId: photo.id);
        final photoLink = api.SyncAlbumToAssetV1(albumId: albumId, assetId: photo.id);
        final videoLink = api.SyncAlbumToAssetV1(albumId: albumId, assetId: video.id);
        final update = SyncEvent(type: .albumToAssetV1, data: photoLink, ack: 'AlbumToAssetV1|$photoTime');
        final backfill = SyncEvent(
          type: .albumToAssetBackfillV1,
          data: videoLink,
          ack: 'AlbumToAssetBackfillV1|$photoTime|$videoTime',
        );
        await sync.updateAlbumToAssetsV1([
          (link: videoLink, addedAtMs: backfill.albumMembershipTimeMs),
          (link: photoLink, addedAtMs: update.albumMembershipTimeMs),
          (link: photoLink, addedAtMs: null),
        ]);
      }
      const options = (recentlyAdded: true, favoritesOnly: false, mediaType: null);
      final first = sut.remoteAlbum(album.id, .day, options: options);
      final second = sut.remoteAlbum(otherAlbum.id, .month, options: options);
      expect((await first.bucketSource().first).single.assetCount, 2);
      expect((await first.assetSource(0, 1)).single.id, photo.id);
      expect((await first.assetSource(1, 1)).single.id, video.id);
      expect((await second.assetSource(0, 2)).map((a) => a.id), [video.id, photo.id]);
    });

    test('filters bucket counts and asset pages by album, media type and personal favorites', () async {
      final user = await ctx.newUser();
      final partner = await ctx.newUser();
      await ctx.newAuthUser(id: user.id);
      final album = await ctx.newRemoteAlbum(ownerId: partner.id);
      final photo = await ctx.newRemoteAsset(ownerId: user.id, isFavorite: true);
      final video = await ctx.newRemoteAsset(ownerId: user.id, type: .video, isFavorite: true);
      final otherVideo = await ctx.newRemoteAsset(ownerId: user.id, type: .video);
      final partnerPhoto = await ctx.newRemoteAsset(ownerId: partner.id, isFavorite: true);
      final trashed = await ctx.newRemoteAsset(
        ownerId: user.id,
        type: .video,
        deletedAt: DateTime.utc(2026),
        isFavorite: true,
      );
      await ctx.newRemoteAsset(ownerId: user.id, type: .video, isFavorite: true);
      for (final asset in [photo, video, otherVideo, partnerPhoto, trashed]) {
        await ctx.newRemoteAlbumAsset(albumId: album.id, assetId: asset.id);
      }
      for (final group in [GroupAssetsBy.day, GroupAssetsBy.month, GroupAssetsBy.none]) {
        for (final (type, favorites, expected) in [
          (null, false, [photo.id, video.id, otherVideo.id, partnerPhoto.id]),
          (null, true, [photo.id, video.id]),
          (AssetType.image, true, [photo.id]),
          (AssetType.video, false, [video.id, otherVideo.id]),
          (AssetType.video, true, [video.id]),
        ]) {
          final query = sut.remoteAlbum(
            album.id,
            group,
            options: (recentlyAdded: false, favoritesOnly: favorites, mediaType: type),
          );
          expect((await query.bucketSource().first).fold(0, (sum, b) => sum + b.assetCount), expected.length);
          expect((await query.assetSource(0, 10)).map((a) => a.id), unorderedEquals(expected));
        }
      }
    });

    test('orders shifted album assets in both directions and keeps normal asset order (#28852)', () async {
      final user = await ctx.newUser();
      final descendingAlbum = await ctx.newRemoteAlbum(ownerId: user.id, order: .desc);
      final ascendingAlbum = await ctx.newRemoteAlbum(ownerId: user.id, order: .asc);
      final shiftedLater = await ctx.newRemoteAsset(
        ownerId: user.id,
        createdAt: DateTime.utc(2024, 9, 2, 12),
        localDateTime: DateTime.utc(2024, 9, 3, 12),
      );
      final shiftedEarlier = await ctx.newRemoteAsset(
        ownerId: user.id,
        createdAt: DateTime.utc(2024, 9, 3, 12),
        localDateTime: DateTime.utc(2024, 9, 2, 12),
      );
      final normalLater = await ctx.newRemoteAsset(
        ownerId: user.id,
        createdAt: DateTime.utc(2024, 9, 4, 14),
        localDateTime: DateTime.utc(2024, 9, 4, 14),
      );
      final normalEarlier = await ctx.newRemoteAsset(
        ownerId: user.id,
        createdAt: DateTime.utc(2024, 9, 4, 12),
        localDateTime: DateTime.utc(2024, 9, 4, 12),
      );
      final seeded = [shiftedLater, shiftedEarlier, normalLater, normalEarlier];
      for (final asset in seeded) {
        await ctx.newRemoteAlbumAsset(albumId: descendingAlbum.id, assetId: asset.id);
        await ctx.newRemoteAlbumAsset(albumId: ascendingAlbum.id, assetId: asset.id);
      }

      final descending = sut.remoteAlbum(descendingAlbum.id, .day);
      final ascending = sut.remoteAlbum(ascendingAlbum.id, .day);

      final buckets = await descending.bucketSource().first;
      expect(buckets, hasLength(3));
      expect(buckets.map((bucket) => bucket.assetCount), [2, 1, 1]);

      final descendingAssets = await descending.assetSource(0, 10);
      expect(descendingAssets.map((asset) => (asset as RemoteAsset).id), [
        normalLater.id,
        normalEarlier.id,
        shiftedLater.id,
        shiftedEarlier.id,
      ]);

      final ascendingAssets = await ascending.assetSource(0, 10);
      expect(ascendingAssets.map((asset) => (asset as RemoteAsset).id), [
        shiftedEarlier.id,
        shiftedLater.id,
        normalEarlier.id,
        normalLater.id,
      ]);
    });
  });

  group('person assets', () {
    test('includes partner assets even when the partner is not shown in the timeline', () async {
      final user = await ctx.newUser();
      final partner = await ctx.newUser();
      final stranger = await ctx.newUser();
      await ctx.newPartner(sharedById: partner.id, sharedWithId: user.id, inTimeline: false);

      final person = await ctx.newPerson(ownerId: user.id);
      final partnerAsset = await ctx.newRemoteAsset(ownerId: partner.id);
      final strangerAsset = await ctx.newRemoteAsset(ownerId: stranger.id);
      await ctx.newFace(assetId: partnerAsset.id, personId: person.id);
      await ctx.newFace(assetId: strangerAsset.id, personId: person.id);

      final assets = await sut.person(user.id, person.id, .day).assetSource(0, 10);
      expect(assets.map((a) => (a as RemoteAsset).id), [partnerAsset.id]);
    });

    test('does not duplicate an asset that has multiple face records for the same person', () async {
      // Regression check for #26723: an INNER JOIN between remote_asset_entity and asset_face_entity
      // fanned out one asset into N rows when N face records pointed at the same (asset, person) pair
      final user = await ctx.newUser();
      final asset = await ctx.newRemoteAsset(ownerId: user.id);

      final person = await ctx.newPerson(ownerId: user.id);
      await ctx.newFace(assetId: asset.id, personId: person.id);
      await ctx.newFace(assetId: asset.id, personId: person.id);

      final query = sut.person(user.id, person.id, .day);

      final buckets = await query.bucketSource().first;
      expect(buckets, hasLength(1));
      expect(buckets.single.assetCount, 1);

      final assets = await query.assetSource(0, 10);
      expect(assets, hasLength(1));
      expect((assets.first as RemoteAsset).id, asset.id);
    });

    test('orders shifted person assets by effective date (#28852)', () async {
      final user = await ctx.newUser();
      final person = await ctx.newPerson(ownerId: user.id);
      final shiftedLater = await ctx.newRemoteAsset(
        ownerId: user.id,
        createdAt: DateTime.utc(2024, 9, 2, 12),
        localDateTime: DateTime.utc(2024, 9, 3, 12),
      );
      final shiftedEarlier = await ctx.newRemoteAsset(
        ownerId: user.id,
        createdAt: DateTime.utc(2024, 9, 3, 12),
        localDateTime: DateTime.utc(2024, 9, 2, 12),
      );
      await ctx.newFace(assetId: shiftedLater.id, personId: person.id);
      await ctx.newFace(assetId: shiftedEarlier.id, personId: person.id);

      final query = sut.person(user.id, person.id, .day);

      final buckets = await query.bucketSource().first;
      expect(buckets, hasLength(2));

      final assets = await query.assetSource(0, 10);
      expect(assets.map((asset) => (asset as RemoteAsset).id), [shiftedLater.id, shiftedEarlier.id]);
    });
  });

  group('live photos', () {
    test('remote-only live photo contains livePhotoVideoId and is marked as a motion photo', () async {
      final user = await ctx.newUser();
      final asset = await ctx.newRemoteAsset(ownerId: user.id, livePhotoVideoId: 'motion-photo-1');

      final assets = await sut.main([user.id], .day).assetSource(0, 10);

      expect(assets, hasLength(1));
      final remote = assets.single as RemoteAsset;
      expect(remote.id, asset.id);
      expect(remote.livePhotoVideoId, 'motion-photo-1');
      expect(remote.isMotionPhoto, isTrue);
      expect(remote.localId, isNull);
    });

    test('merged live photo resolves localId and is marked as a motion photo', () async {
      final user = await ctx.newUser();
      const checksum = 'shared-live-photo-checksum';
      final asset = await ctx.newRemoteAsset(ownerId: user.id, checksum: checksum, livePhotoVideoId: 'motion-photo-2');
      final local = await ctx.newLocalAsset(checksum: checksum);

      final assets = await sut.main([user.id], .day).assetSource(0, 10);

      expect(assets, hasLength(1));
      final remote = assets.single as RemoteAsset;
      expect(remote.id, asset.id);
      expect(remote.livePhotoVideoId, 'motion-photo-2');
      expect(remote.isMotionPhoto, isTrue);
      expect(remote.localId, local.id);
    });
  });

  group('localAlbum assets', () {
    late String userId;
    late String otherUserId;

    setUp(() async {
      final user = await ctx.newUser();
      userId = user.id;
      await ctx.newAuthUser(id: userId);
      final other = await ctx.newUser();
      otherUserId = other.id;
    });

    test('does not duplicate assets when a partner shares the checksum', () async {
      const checksum = 'shared-partner-checksum';
      final album = await ctx.newLocalAlbum();
      final local = await ctx.newLocalAsset(checksum: checksum);
      await ctx.newLocalAlbumAsset(albumId: album.id, assetId: local.id);
      final myRemote = await ctx.newRemoteAsset(ownerId: userId, checksum: checksum);
      await ctx.newRemoteAsset(ownerId: otherUserId, checksum: checksum);

      final assets = await sut.localAlbum(album.id, .day).assetSource(0, 10);

      expect(assets, hasLength(1));
      final asset = assets.single as LocalAsset;
      expect(asset.id, local.id);
      // Must resolve the current user's remote id
      expect(asset.remoteId, myRemote.id);
    });

    test('bucket count ignores a partner sharing the checksum', () async {
      const checksum = 'shared-partner-checksum';
      final album = await ctx.newLocalAlbum();
      final local = await ctx.newLocalAsset(checksum: checksum);
      await ctx.newLocalAlbumAsset(albumId: album.id, assetId: local.id);
      await ctx.newRemoteAsset(ownerId: userId, checksum: checksum);
      await ctx.newRemoteAsset(ownerId: otherUserId, checksum: checksum);

      final buckets = await sut.localAlbum(album.id, .day).bucketSource().first;

      expect(buckets, hasLength(1));
      expect(buckets.single.assetCount, 1);
    });
  });
}
