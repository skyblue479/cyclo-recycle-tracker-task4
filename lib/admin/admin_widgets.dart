import 'package:material_ui/material_ui.dart';

const Color adminPrimaryGreen = Color(0xFF237A57);
const Color adminDarkGreen = Color(0xFF185C40);
const Color adminLightGreen = Color(0xFFE8F5EE);
const Color adminBackground = Color(0xFFF7FAF8);

class AdminPageFrame extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const AdminPageFrame({
    super.key,
    required this.child,
    this.maxWidth = 1120,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

class AdminStatusPill extends StatelessWidget {
  final String status;
  const AdminStatusPill({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final key = status.toLowerCase();
    final Color color = key == 'approved'
        ? Colors.green.shade700
        : key == 'rejected'
            ? Colors.red.shade700
            : Colors.orange.shade800;
    final Color background = key == 'approved'
        ? Colors.green.shade50
        : key == 'rejected'
            ? Colors.red.shade50
            : Colors.orange.shade50;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status.toUpperCase(),
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800),
      ),
    );
  }
}

class AdminMetricCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? tint;

  const AdminMetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.tint,
  });

  @override
  Widget build(BuildContext context) {
    final color = tint ?? adminPrimaryGreen;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Colors.black.withValues(alpha: 0.045)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 25),
          const SizedBox(height: 12),
          Text(value, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
        ],
      ),
    );
  }
}

class AdminPageHeading extends StatelessWidget {
  final String title;
  final String subtitle;
  const AdminPageHeading({super.key, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: adminDarkGreen)),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 13)),
        ],
      ),
    );
  }
}

class AdminEmptyState extends StatelessWidget {
  final String title;
  final String message;
  final IconData icon;
  const AdminEmptyState({super.key, required this.title, required this.message, this.icon = Icons.inbox_outlined});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17)),
      child: Column(
        children: [
          Icon(icon, size: 48, color: Colors.grey.shade400),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 5),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 12)),
        ],
      ),
    );
  }
}

void showAdminMessage(BuildContext context, String message, {bool isError = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: isError ? Colors.red.shade700 : adminDarkGreen,
      behavior: SnackBarBehavior.floating,
    ));
}
