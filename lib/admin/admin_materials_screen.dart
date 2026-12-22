import 'package:material_ui/material_ui.dart';

import '../models/material_item.dart';
import '../services/cyclo_repository.dart';
import 'admin_widgets.dart';

class AdminMaterialsScreen extends StatelessWidget {
  final CycloRepository repository;
  const AdminMaterialsScreen({super.key, required this.repository});

  Future<void> _edit(BuildContext context, {MaterialItem? existing}) async {
    final result = await showDialog<_MaterialFormValue>(context: context, builder: (_) => _MaterialDialog(existing: existing));
    if (result == null || !context.mounted) return;
    try {
      final item = MaterialItem(id: existing?.id ?? 'MAT-${DateTime.now().microsecondsSinceEpoch}', name: result.name, pointsPerKg: result.rate);
      if (existing == null) {
        await repository.createMaterial(item);
      } else {
        await repository.updateMaterial(item);
      }
      if (!context.mounted) return;
      showAdminMessage(context, existing == null ? 'Material added.' : 'Material rate updated.');
    } catch (error) {
      if (!context.mounted) return;
      showAdminMessage(context, error.toString().replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  Future<void> _delete(BuildContext context, MaterialItem item) async {
    final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('Delete Material?'),
      content: Text('Remove ${item.name}? A material referenced by existing submissions cannot be deleted.'),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')), ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white), child: const Text('Delete'))],
    ));
    if (confirmed != true || !context.mounted) return;
    try {
      await repository.deleteMaterial(item.id);
      if (context.mounted) showAdminMessage(context, 'Material deleted.');
    } catch (error) {
      if (context.mounted) showAdminMessage(context, error.toString().replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: repository,
      builder: (context, _) => Scaffold(
        backgroundColor: adminBackground,
        appBar: AppBar(title: const Text('Material Rates', style: TextStyle(fontWeight: FontWeight.bold)), backgroundColor: Colors.white, foregroundColor: adminPrimaryGreen, elevation: 0),
        floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(context), backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white, icon: const Icon(Icons.add), label: const Text('Add Material')),
        body: AdminPageFrame(child: ListView(padding: const EdgeInsets.all(16), children: [
          const AdminPageHeading(title: 'Manage point rates', subtitle: 'These rates are used by the User submission form and recalculated when an admin verifies a record.'),
          ...repository.materials.map((item) => Card(color: Colors.white, elevation: 0, margin: const EdgeInsets.only(bottom: 10), child: ListTile(
            leading: const CircleAvatar(backgroundColor: adminLightGreen, child: Icon(Icons.recycling, color: adminPrimaryGreen)),
            title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${item.pointsPerKg} points per kg${item.isActive ? '' : ' • inactive'}'),
            trailing: Wrap(spacing: 0, children: [IconButton(tooltip: 'Edit rate', onPressed: () => _edit(context, existing: item), icon: const Icon(Icons.edit_outlined)), IconButton(tooltip: 'Delete material', onPressed: () => _delete(context, item), icon: const Icon(Icons.delete_outline, color: Colors.red))]),
          ))),
          const SizedBox(height: 60),
        ])),
      ),
    );
  }
}

class _MaterialFormValue {
  final String name;
  final int rate;
  const _MaterialFormValue(this.name, this.rate);
}

class _MaterialDialog extends StatefulWidget {
  final MaterialItem? existing;
  const _MaterialDialog({required this.existing});
  @override
  State<_MaterialDialog> createState() => _MaterialDialogState();
}

class _MaterialDialogState extends State<_MaterialDialog> {
  late final TextEditingController _name;
  late final TextEditingController _rate;
  String? _error;
  @override
  void initState() { super.initState(); _name = TextEditingController(text: widget.existing?.name ?? ''); _rate = TextEditingController(text: widget.existing?.pointsPerKg.toString() ?? ''); }
  @override
  void dispose() { _name.dispose(); _rate.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.existing == null ? 'Add Material' : 'Edit Material Rate'),
    content: SizedBox(width: 380, child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: _name, decoration: const InputDecoration(labelText: 'Material name')),
      const SizedBox(height: 10),
      TextField(controller: _rate, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Points per kg')),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12))),
    ])),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      ElevatedButton(onPressed: () { final rate = int.tryParse(_rate.text.trim()); if (_name.text.trim().isEmpty || rate == null || rate <= 0 || rate > 10000) { setState(() => _error = 'Enter a material name and a rate from 1 to 10000.'); return; } Navigator.pop(context, _MaterialFormValue(_name.text.trim(), rate)); }, style: ElevatedButton.styleFrom(backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white), child: const Text('Save')),
    ],
  );
}
