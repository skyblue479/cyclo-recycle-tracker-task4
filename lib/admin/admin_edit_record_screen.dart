import 'package:material_ui/material_ui.dart';

import '../models/recycle_record.dart';
import '../services/cyclo_repository.dart';
import '../services/firestore_cyclo_repository.dart';
import 'admin_widgets.dart';

class AdminEditRecordScreen extends StatefulWidget {
  final CycloRepository repository;
  final String recordId;
  final String adminName;

  const AdminEditRecordScreen({super.key, required this.repository, required this.recordId, required this.adminName});

  @override
  State<AdminEditRecordScreen> createState() => _AdminEditRecordScreenState();
}

class _AdminEditRecordScreenState extends State<AdminEditRecordScreen> {
  final _weightController = TextEditingController();
  final _reasonController = TextEditingController();
  final _notesController = TextEditingController();
  String? _material;
  String? _centre;
  String _status = 'Pending';
  String? _error;

  RecycleRecord? get _record => widget.repository.recordById(widget.recordId);

  @override
  void initState() {
    super.initState();
    final record = _record;
    if (record != null) {
      _weightController.text = record.effectiveWeight.toStringAsFixed(1);
      _reasonController.text = record.rejectionReason ?? '';
      _notesController.text = record.adminNotes;
      _material = record.effectiveMaterial;
      _centre = record.collectionPoint;
      _status = record.status;
    }
  }

  @override
  void dispose() {
    _weightController.dispose();
    _reasonController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save(RecycleRecord record) async {
    final weight = double.tryParse(_weightController.text);
    if (weight == null || !weight.isFinite || weight <= 0 || weight > 1000) {
      setState(() => _error = 'Enter a valid weight between 0 and 1000 kg.');
      return;
    }
    if (_material == null || widget.repository.materialByName(_material!) == null) {
      setState(() => _error = 'Choose a valid active material.');
      return;
    }
    if (_centre == null || _centre!.trim().isEmpty) {
      setState(() => _error = 'Choose a collection point.');
      return;
    }
    if (_status == 'Rejected' && _reasonController.text.trim().isEmpty) {
      setState(() => _error = 'A rejection reason is required for rejected records.');
      return;
    }
    try {
      await widget.repository.updateSubmission(
        recordId: record.id,
        verifiedBy: widget.adminName,
        material: _material!,
        verifiedWeight: weight,
        collectionPoint: _centre!,
        status: _status,
        rejectionReason: _reasonController.text,
        adminNotes: _notesController.text,
      );
      if (!mounted) return;
      showAdminMessage(context, 'Submission updated successfully.');
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString().replaceFirst('Bad state: ', '').replaceFirst('Invalid argument(s): ', ''));
    }
  }

  Future<void> _delete(RecycleRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Submission?'),
        content: Text('Delete ${record.id} from ${record.userName}? If it has credited points, removing the record also removes its contribution from the user balance.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white), child: const Text('Delete Record')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.deleteSubmission(record.id, deletedBy: widget.adminName);
      if (!mounted) return;
      showAdminMessage(context, 'Submission deleted successfully.');
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      showAdminMessage(context, error.toString().replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.repository,
      builder: (context, _) {
        final record = _record;
        if (record == null) return Scaffold(appBar: AppBar(title: const Text('Edit Record')), body: const Center(child: Text('Record not found.')));
        final materials = widget.repository.materials.where((item) => item.isActive).toList();
        final centres = widget.repository.centres;
        if (_material == null || !materials.any((item) => item.name == _material)) _material = materials.isEmpty ? null : materials.first.name;
        if (_centre == null || !centres.any((item) => item.name == _centre)) _centre = centres.isEmpty ? null : centres.first.name;
        return Scaffold(
          backgroundColor: adminBackground,
          appBar: AppBar(title: const Text('Update Record', style: TextStyle(fontWeight: FontWeight.bold)), backgroundColor: Colors.white, foregroundColor: adminPrimaryGreen, elevation: 0, actions: [IconButton(tooltip: 'Delete record', onPressed: () => _delete(record), icon: const Icon(Icons.delete_outline, color: Colors.red))]),
          body: AdminPageFrame(child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Row(children: [Expanded(child: Text(record.id, style: const TextStyle(fontWeight: FontWeight.bold, color: adminDarkGreen))), AdminStatusPill(status: record.status)]),
              const SizedBox(height: 5),
              Text('${record.userName} • ${record.userId}', style: const TextStyle(color: Colors.grey, fontSize: 12)),
              const SizedBox(height: 18),
              const Text('Original submission (audit reference)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 8),
              Card(color: Colors.white, elevation: 0, child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
                _auditRow('Submitted material', record.material),
                _auditRow('Submitted weight', '${record.weight.toStringAsFixed(1)} kg'),
                _auditRow('Estimated points', '${record.points} pts'),
                _auditRow('Submitted centre', record.collectionPoint),
                _auditRow('Photo evidence', record.hasEvidence ? 'Attached' : 'Placeholder / unavailable'),
                _auditRow('Previously credited', record.pointsCredited ? '${record.effectivePoints} pts' : 'No'),
              ]))),
              const SizedBox(height: 18),
              const Text('Record updates', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 9),
              DropdownButtonFormField<String>(key: ValueKey(_material), initialValue: _material, isExpanded: true, decoration: InputDecoration(labelText: 'Material', filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(13))), items: materials.map((item) => DropdownMenuItem(value: item.name, child: Text('${item.name} • ${item.pointsPerKg} pts/kg'))).toList(), onChanged: (value) => setState(() { _material = value; _error = null; })),
              const SizedBox(height: 12),
              TextField(controller: _weightController, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Verified / updated weight (kg)', prefixIcon: const Icon(Icons.scale_outlined), filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(13))), onChanged: (_) => setState(() => _error = null)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(key: ValueKey(_centre), initialValue: _centre, isExpanded: true, decoration: InputDecoration(labelText: 'Collection point', filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(13))), items: centres.map((item) => DropdownMenuItem(value: item.name, child: Text(item.name, overflow: TextOverflow.ellipsis))).toList(), onChanged: (value) => setState(() { _centre = value; _error = null; })),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(key: ValueKey(_status), initialValue: _status, decoration: InputDecoration(labelText: 'Status', filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(13))), items: [const DropdownMenuItem(value: 'Pending', child: Text('Pending Admin Verification')), if (widget.repository is! FirestoreCycloRepository || record.isApproved) const DropdownMenuItem(value: 'Approved', child: Text('Approved')), const DropdownMenuItem(value: 'Rejected', child: Text('Rejected'))], onChanged: (value) => setState(() { _status = value ?? 'Pending'; _error = null; })),
              if (_status == 'Rejected') ...[
                const SizedBox(height: 12),
                TextField(controller: _reasonController, maxLines: 2, decoration: InputDecoration(labelText: 'Rejection reason (required)', filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(13))), onChanged: (_) => setState(() => _error = null)),
              ],
              const SizedBox(height: 12),
              TextField(controller: _notesController, maxLines: 3, decoration: InputDecoration(labelText: 'Admin notes (optional)', filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)))),
              const SizedBox(height: 12),
              if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: adminLightGreen, borderRadius: BorderRadius.circular(14)), child: Text('Recalculated estimate: ${((double.tryParse(_weightController.text) ?? 0) * (widget.repository.materialByName(_material ?? '')?.pointsPerKg ?? 0)).round()} pts', style: const TextStyle(color: adminDarkGreen, fontWeight: FontWeight.bold))),
              const SizedBox(height: 15),
              SizedBox(height: 49, child: ElevatedButton.icon(onPressed: () => _save(record), icon: const Icon(Icons.save_outlined), label: const Text('Save Changes'), style: ElevatedButton.styleFrom(backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))))),
              const SizedBox(height: 10),
              OutlinedButton.icon(onPressed: () => _delete(record), icon: const Icon(Icons.delete_outline), label: const Text('Delete Submission'), style: OutlinedButton.styleFrom(foregroundColor: Colors.red.shade700)),
            ],
          )),
        );
      },
    );
  }

  Widget _auditRow(String label, String value) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 130, child: Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11))), Expanded(child: Text(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)))]));
}
