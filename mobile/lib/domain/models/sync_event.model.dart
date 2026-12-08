import 'package:openapi/api.dart';

class SyncEvent {
  final SyncEntityType type;
  final Object data;
  final String ack;

  const SyncEvent({required this.type, required this.data, required this.ack});

  // Album links are inserted or deleted. Their server-generated UUIDv7 identifies
  // the insert, including when a shared album is backfilled on a new device.
  int? get albumMembershipTimeMs {
    final parts = ack.split('|');
    final id = switch ((type, parts)) {
      (SyncEntityType.albumToAssetV1, [_, final id]) => id,
      (SyncEntityType.albumToAssetBackfillV1, [_, _, final id]) => id,
      _ => '',
    };
    if (id.length != 36 || id[14] != '7') {
      return null;
    }
    return int.tryParse(id.substring(0, 8) + id.substring(9, 13), radix: 16);
  }

  @override
  String toString() => 'SyncEvent(type: $type, data: $data, ack: $ack)';
}
