import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/app_notification.dart';
import 'firestore_catalogue_source.dart';

/// Immutable notification snapshot. Legacy mutable models are defensive copies.
class PersistentNotification {
  final String id;
  final String? recipientUid;
  final String title;
  final String message;
  final String type;
  final DateTime createdAt;
  final bool isRead;

  const PersistentNotification({
    required this.id, required this.recipientUid, required this.title,
    required this.message, required this.type, required this.createdAt,
    required this.isRead,
  });

  AppNotification toLegacy() => AppNotification(
    id: id, userId: recipientUid ?? '*', title: title, message: message,
    type: type, createdAt: createdAt, isRead: isRead,
  );
}

class FirestoreNotificationMapper {
  const FirestoreNotificationMapper._();

  static String _text(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Invalid notification field: $key');
    }
    return value;
  }

  static List<PersistentNotification> merge(
    NotificationDocuments documents, {required String ownerUid}
  ) {
    if (ownerUid.isEmpty || ownerUid.contains('/')) {
      throw const FormatException('Invalid notification owner.');
    }
    final states = <String, (bool, bool)>{};
    for (final doc in documents.states) {
      final read = doc.data['is_read'];
      final hidden = doc.data['is_hidden'];
      if (doc.id.isEmpty || doc.id.contains('/') ||
          states.containsKey(doc.id) || read is! bool || hidden is! bool) {
        throw const FormatException('Invalid notification state.');
      }
      states[doc.id] = (read, hidden);
    }

    final result = <PersistentNotification>[];
    final seen = <String>{};
    void add(CatalogueDocument doc, String? expectedRecipient) {
      final d = doc.data;
      if (!d.containsKey('recipient_uid') || d['recipient_uid'] != expectedRecipient) {
        throw const FormatException('Notification recipient mismatch.');
      }
      if (doc.id.isEmpty || doc.id.contains('/') || !seen.add(doc.id)) {
        throw const FormatException('Invalid or duplicate notification ID.');
      }
      final createdAt = d['created_at'];
      if (createdAt is! Timestamp) {
        throw const FormatException('Invalid notification timestamp.');
      }
      final type = _text(d, 'type');
      if (!const ['approved', 'rejected', 'updated', 'status', 'deleted',
        'material_rate', 'announcement'].contains(type)) {
        throw const FormatException('Invalid notification type.');
      }
      final state = states[doc.id];
      final item = PersistentNotification(
        id: doc.id, recipientUid: expectedRecipient,
        title: _text(d, 'title'), message: _text(d, 'message'),
        type: type, createdAt: createdAt.toDate(), isRead: state?.$1 ?? false,
      );
      if (state?.$2 != true) result.add(item);
    }
    for (final doc in documents.personal) {
      add(doc, ownerUid);
    }
    for (final doc in documents.broadcasts) {
      add(doc, null);
    }
    result.sort((a, b) {
      final order = b.createdAt.compareTo(a.createdAt);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
    return List.unmodifiable(result);
  }
}
