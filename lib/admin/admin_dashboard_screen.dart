import 'package:material_ui/material_ui.dart';

import '../services/cyclo_repository.dart';
import '../services/firestore_cyclo_repository.dart';
import 'admin_centres_screen.dart';
import 'admin_materials_screen.dart';
import 'admin_notifications_screen.dart';
import 'admin_records_screen.dart';
import 'admin_widgets.dart';

class AdminDashboardScreen extends StatelessWidget {
  final CycloRepository repository;
  final String adminName;

  final bool readOnlyPreview;
  final Future<void> Function()? onFirebaseLogout;

  const AdminDashboardScreen({super.key, required this.repository, required this.adminName,
    this.readOnlyPreview = false, this.onFirebaseLogout});

  Future<void> _logout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out of Admin?'),
        content: const Text('Your admin session will end and protected pages will be closed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white),
            child: const Text('Log Out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final logout = onFirebaseLogout;
    if (logout != null) {
      await logout();
      return;
    }
    // The admin dashboard replaced the login route after successful sign-in.
    // Returning to the first route closes all admin-only pages and returns
    // the user to the main application without creating a login/dashboard
    // import cycle.
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _open(BuildContext context, Widget page) {
    if (readOnlyPreview) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Management will be enabled after Firestore repository integration.')),
      );
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: repository,
      builder: (context, _) {
        final records = repository.records;
        final pending = records.where((record) => record.isPending).length;
        final approved = records.where((record) => record.isApproved && record.pointsCredited).length;
        final rejected = records.where((record) => record.isRejected).length;
        final creditedRecords = records.where((record) => record.isApproved && record.pointsCredited);
        final totalWeight = creditedRecords.fold<double>(0, (sum, record) => sum + record.effectiveWeight);
        final creditedPoints = creditedRecords.fold<int>(0, (sum, record) => sum + record.effectivePoints);
        return Scaffold(
          backgroundColor: adminBackground,
          appBar: AppBar(
            title: const Text('Admin Dashboard', style: TextStyle(fontWeight: FontWeight.bold)),
            backgroundColor: Colors.white,
            foregroundColor: adminPrimaryGreen,
            elevation: 0,
            actions: [IconButton(tooltip: 'Logout', onPressed: () => _logout(context), icon: const Icon(Icons.logout))],
          ),
          body: AdminPageFrame(child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Text('Welcome, $adminName', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: adminDarkGreen)),
              const SizedBox(height: 4),
              const Text('Review recycling activity and keep Cyclo running smoothly.', style: TextStyle(color: Colors.grey)),
              if (readOnlyPreview) ...[
                const SizedBox(height: 12),
                const Card(child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Development preview: Firebase admin identity verified. Metrics are placeholders; management is disabled until Firestore integration.'),
                )),
              ],
              const SizedBox(height: 20),
              const Text('Submission overview', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 11),
              GridView.count(
                crossAxisCount: MediaQuery.sizeOf(context).width > 650 ? 3 : 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 1.45,
                children: [
                  AdminMetricCard(label: 'Pending Verification', value: '$pending', icon: Icons.pending_actions, tint: Colors.orange.shade800),
                  AdminMetricCard(label: 'Approved / Verified', value: '$approved', icon: Icons.verified_outlined),
                  AdminMetricCard(label: 'Rejected', value: '$rejected', icon: Icons.cancel_outlined, tint: Colors.red.shade700),
                  AdminMetricCard(label: 'Verified Weight', value: '${totalWeight.toStringAsFixed(1)} kg', icon: Icons.scale_outlined),
                  AdminMetricCard(label: 'Points Credited', value: '$creditedPoints', icon: Icons.stars_outlined),
                  AdminMetricCard(label: 'Total Submissions', value: '${records.length}', icon: Icons.receipt_long_outlined),
                ],
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(16)),
                child: Row(
                  children: [
                    const Icon(Icons.hourglass_top_rounded, color: Colors.orange),
                    const SizedBox(width: 10),
                    Expanded(child: Text('$pending submission(s) need admin attention.', style: const TextStyle(fontWeight: FontWeight.w600))),
                    TextButton(onPressed: () => _open(context, AdminRecordsScreen(repository: repository, adminName: adminName, initialFilter: 'Pending')), child: const Text('Review')),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const Text('Management', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 10),
              _AdminMenuTile(icon: Icons.assignment_outlined, title: 'View All Submissions', subtitle: 'Search, filter, verify, edit and delete records', onTap: () => _open(context, AdminRecordsScreen(repository: repository, adminName: adminName))),
              _AdminMenuTile(icon: Icons.location_on_outlined, title: 'Recycling Centres', subtitle: 'Manage centre details and GPS coordinates', onTap: () => _open(context, AdminCentresScreen(repository: repository))),
              _AdminMenuTile(icon: Icons.notifications_active_outlined, title: 'Notifications & Announcements', subtitle: 'Review alerts and broadcast messages', onTap: () => _open(context, AdminNotificationsScreen(repository: repository))),
              _AdminMenuTile(icon: Icons.recycling_outlined, title: 'Material Point Rates', subtitle: 'Manage recyclable materials and points per kg', onTap: () => _open(context, AdminMaterialsScreen(repository: repository))),
              const SizedBox(height: 14),
              Text(readOnlyPreview
                  ? 'Firebase admin preview — no management writes enabled.'
                  : repository is FirestoreCycloRepository
                      ? 'Assessment mode: changes saved to Firestore. Evidence-based approval is deferred.'
                      : 'Demo mode: records and admin changes are kept in memory until the app restarts.',
                  style: const TextStyle(color: Colors.grey, fontSize: 11), textAlign: TextAlign.center),
            ],
          )),
        );
      },
    );
  }
}

class _AdminMenuTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _AdminMenuTile({required this.icon, required this.title, required this.subtitle, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
        leading: CircleAvatar(backgroundColor: adminLightGreen, child: Icon(icon, color: adminPrimaryGreen)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 11, color: Colors.grey)),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
