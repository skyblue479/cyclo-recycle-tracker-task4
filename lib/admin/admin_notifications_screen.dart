import 'package:material_ui/material_ui.dart';

import '../models/app_notification.dart';
import '../services/cyclo_repository.dart';
import 'admin_widgets.dart';

class AdminNotificationsScreen extends StatelessWidget {
  final CycloRepository repository;
  const AdminNotificationsScreen({super.key, required this.repository});

  Future<void> _compose(BuildContext context) async {
    final result = await showDialog<_AnnouncementData>(context: context, builder: (_) => const _AnnouncementDialog());
    if (result == null || !context.mounted) return;
    try {
      await repository.sendAnnouncement(title: result.title, message: result.message);
      if (!context.mounted) return;
      showAdminMessage(context, 'Announcement broadcast to all users.');
    } catch (error) {
      if (!context.mounted) return;
      showAdminMessage(context, error.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: repository,
      builder: (context, _) {
        final items = repository.notifications;
        return Scaffold(
          backgroundColor: adminBackground,
          appBar: AppBar(title: const Text('Notifications', style: TextStyle(fontWeight: FontWeight.bold)), backgroundColor: Colors.white, foregroundColor: adminPrimaryGreen, elevation: 0),
          floatingActionButton: FloatingActionButton.extended(onPressed: () => _compose(context), backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white, icon: const Icon(Icons.campaign_outlined), label: const Text('Broadcast')),
          body: AdminPageFrame(child: ListView(padding: const EdgeInsets.all(16), children: [
            const AdminPageHeading(title: 'In-app notifications', subtitle: 'Approval, rejection, record and material-rate events are generated automatically. Broadcast an announcement to all users.'),
            if (items.isEmpty)
              const AdminEmptyState(title: 'No notifications yet', message: 'Submission actions and broadcasts will appear here.', icon: Icons.notifications_none),
            ...items.map((item) => _NotificationCard(notification: item, repository: repository)),
            const SizedBox(height: 60),
          ])),
        );
      },
    );
  }
}

class _NotificationCard extends StatelessWidget {
  final AppNotification notification;
  final CycloRepository repository;
  const _NotificationCard({required this.notification, required this.repository});

  Future<void> _delete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Notification?'),
        content: Text('Delete "${notification.title}" from the in-app notification list?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await repository.deleteNotification(notification.id);
      if (context.mounted) showAdminMessage(context, 'Notification deleted.');
    } catch (error) {
      if (context.mounted) showAdminMessage(context, error.toString(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final icon = notification.type == 'approved'
        ? Icons.verified_outlined
        : notification.type == 'rejected'
            ? Icons.cancel_outlined
            : notification.type == 'announcement'
                ? Icons.campaign_outlined
                : Icons.notifications_active_outlined;
    final when = notification.createdAt;
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 9),
      child: ListTile(
        leading: CircleAvatar(backgroundColor: adminLightGreen, child: Icon(icon, color: adminPrimaryGreen)),
        title: Text(notification.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
        subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: Text('${notification.message}\nTo: ${notification.userId == '*' ? 'All users' : notification.userId}\n${when.day}/${when.month}/${when.year} ${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}\n${notification.isRead ? 'Read' : 'Unread'}', style: const TextStyle(fontSize: 11, height: 1.4))),
        isThreeLine: true,
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'read') repository.markNotificationRead(notification.id);
            if (value == 'delete') _delete(context);
          },
          itemBuilder: (_) => [
            if (!notification.isRead) const PopupMenuItem(value: 'read', child: Text('Mark as read')),
            const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ),
    );
  }
}

class _AnnouncementData {
  final String title;
  final String message;
  const _AnnouncementData(this.title, this.message);
}

class _AnnouncementDialog extends StatefulWidget {
  const _AnnouncementDialog();
  @override
  State<_AnnouncementDialog> createState() => _AnnouncementDialogState();
}

class _AnnouncementDialogState extends State<_AnnouncementDialog> {
  final _title = TextEditingController();
  final _message = TextEditingController();
  String? _error;
  @override
  void dispose() { _title.dispose(); _message.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Broadcast Announcement'),
      content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: _title, decoration: const InputDecoration(labelText: 'Announcement title')),
        const SizedBox(height: 10),
        TextField(controller: _message, minLines: 3, maxLines: 5, decoration: const InputDecoration(labelText: 'Message')),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Align(alignment: Alignment.centerLeft, child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)))),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: () { if (_title.text.trim().isEmpty || _message.text.trim().isEmpty) { setState(() => _error = 'Both fields are required.'); return; } Navigator.pop(context, _AnnouncementData(_title.text.trim(), _message.text.trim())); }, style: ElevatedButton.styleFrom(backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white), child: const Text('Send to Users')),
      ],
    );
  }
}
