import 'package:material_ui/material_ui.dart';

import '../models/recycle_record.dart';
import '../services/cyclo_repository.dart';
import 'admin_widgets.dart';

class AdminVerifySubmissionScreen extends StatefulWidget {
  final CycloRepository repository;
  final String recordId;
  final String adminName;

  const AdminVerifySubmissionScreen({super.key, required this.repository, required this.recordId, required this.adminName});

  @override
  State<AdminVerifySubmissionScreen> createState() => _AdminVerifySubmissionScreenState();
}

class _AdminVerifySubmissionScreenState extends State<AdminVerifySubmissionScreen> {
  final _weightController = TextEditingController();
  String? _selectedMaterial;
  String? _pageError;

  RecycleRecord? get _record => widget.repository.recordById(widget.recordId);

  @override
  void initState() {
    super.initState();
    final record = _record;
    if (record != null) {
      _weightController.text = record.effectiveWeight.toStringAsFixed(1);
      _selectedMaterial = record.effectiveMaterial;
    }
  }

  @override
  void dispose() {
    _weightController.dispose();
    super.dispose();
  }

  int get _previewPoints {
    final weight = double.tryParse(_weightController.text) ?? 0;
    final rate = widget.repository.materialByName(_selectedMaterial ?? '')?.pointsPerKg ?? 0;
    return (weight * rate).round();
  }

  Future<void> _showEvidence(RecycleRecord record) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: SizedBox(
          width: MediaQuery.sizeOf(dialogContext).width,
          height: MediaQuery.sizeOf(dialogContext).height * 0.82,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Photo Evidence',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close photo preview',
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: record.hasEvidence
                    ? InteractiveViewer(
                        minScale: 0.8,
                        maxScale: 5,
                        child: Center(
                          child: Image.memory(
                            record.evidence,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const _EvidenceFallback(
                              message: 'The saved image bytes could not be displayed.',
                            ),
                          ),
                        ),
                      )
                    : const _EvidenceFallback(
                        message: 'This seeded demo record uses placeholder evidence. Real user uploads are stored as image bytes in the current prototype.',
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _approve(RecycleRecord record) async {
    final weight = double.tryParse(_weightController.text);
    if (weight == null || !weight.isFinite || weight <= 0 || weight > 1000) {
      setState(() => _pageError = 'Enter a verified weight between 0 and 1000 kg.');
      return;
    }
    final material = _selectedMaterial;
    if (material == null || widget.repository.materialByName(material) == null) {
      setState(() => _pageError = 'Select a valid material.');
      return;
    }
    final points = (weight * widget.repository.materialByName(material)!.pointsPerKg).round();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm Approval'),
        content: Text('Approve this submission?\n\nMaterial: $material\nVerified weight: ${weight.toStringAsFixed(1)} kg\nPoints to credit: $points pts\n\nPoints will be credited once.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), style: ElevatedButton.styleFrom(backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white), child: const Text('Approve & Credit')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.approveSubmission(recordId: record.id, verifiedBy: widget.adminName, verifiedWeight: weight, verifiedMaterial: material);
      if (!mounted) return;
      showAdminMessage(context, '$points points credited to ${record.userName}.');
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      showAdminMessage(context, error.toString().replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  Future<void> _reject(RecycleRecord record) async {
    final reason = await showDialog<String>(context: context, builder: (_) => const _RejectReasonDialog());
    if (reason == null || !mounted) return;
    try {
      await widget.repository.rejectSubmission(recordId: record.id, verifiedBy: widget.adminName, reason: reason);
      if (!mounted) return;
      showAdminMessage(context, 'Submission rejected. No points were credited.');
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
        if (record == null) {
          return Scaffold(appBar: AppBar(title: const Text('Verify Submission')), body: const Center(child: Text('This submission is no longer available.')));
        }
        if (!record.isPending) {
          return Scaffold(appBar: AppBar(title: const Text('Verify Submission')), body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('This submission is already ${record.status.toLowerCase()}. Reopen it from the records list to edit it.'))));
        }
        final rates = widget.repository.materials.where((item) => item.isActive).toList();
        if (_selectedMaterial == null || !rates.any((item) => item.name == _selectedMaterial)) {
          _selectedMaterial = rates.isEmpty ? null : rates.first.name;
        }
        return Scaffold(
          backgroundColor: adminBackground,
          appBar: AppBar(title: const Text('Verify Submission', style: TextStyle(fontWeight: FontWeight.bold)), backgroundColor: Colors.white, foregroundColor: adminPrimaryGreen, elevation: 0),
          body: AdminPageFrame(child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Row(children: [Expanded(child: Text(record.id, style: const TextStyle(color: adminDarkGreen, fontWeight: FontWeight.bold))), AdminStatusPill(status: record.status)]),
              const SizedBox(height: 14),
              const Text('Submission details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 8),
              _detailCard([
                _detail('User', '${record.userName} (${record.userId})'),
                _detail('Collection point', record.collectionPoint),
                _detail('Submitted material', record.material),
                _detail('Submitted weight', '${record.weight.toStringAsFixed(1)} kg'),
                _detail('Estimated points', '${record.points} pts'),
                _detail('Submitted on', '${record.date.day}/${record.date.month}/${record.date.year} ${record.date.hour.toString().padLeft(2, '0')}:${record.date.minute.toString().padLeft(2, '0')}'),
                _detail('Current status', record.status),
              ]),
              const SizedBox(height: 16),
              const Text('Photo evidence review', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 8),
              Card(
                color: Colors.white,
                elevation: 0,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _showEvidence(record),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      SizedBox(width: 76, height: 76, child: ClipRRect(borderRadius: BorderRadius.circular(10), child: record.hasEvidence ? Image.memory(record.evidence, fit: BoxFit.cover, errorBuilder: (_, _, _) => Container(color: adminLightGreen, child: const Icon(Icons.broken_image_outlined, color: adminPrimaryGreen))) : Container(color: adminLightGreen, child: const Icon(Icons.image_not_supported_outlined, color: adminPrimaryGreen, size: 32)))),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(record.hasEvidence ? (record.evidenceName ?? 'Uploaded evidence') : 'Placeholder / missing image', style: const TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 4), const Text('Tap to open full-screen zoom review.', style: TextStyle(color: Colors.grey, fontSize: 11))])),
                      const Icon(Icons.zoom_in, color: adminPrimaryGreen),
                    ]),
                  ),
                ),
              ),
              Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(13)), child: const Text('The uploaded photo is supporting evidence. It is not automatic proof of the actual weight or recycling transaction. Confirm the displayed scale reading before approval.', style: TextStyle(fontSize: 12, height: 1.4))),
              const SizedBox(height: 18),
              const Text('Verify and adjust', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey(_selectedMaterial),
                initialValue: _selectedMaterial,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Verified material', filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(13))),
                items: rates.map((item) => DropdownMenuItem(value: item.name, child: Text('${item.name} • ${item.pointsPerKg} pts/kg'))).toList(),
                onChanged: (value) => setState(() { _selectedMaterial = value; _pageError = null; }),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _weightController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() => _pageError = null),
                decoration: InputDecoration(labelText: 'Verified weight (kg)', prefixIcon: const Icon(Icons.scale_outlined), filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(13))),
              ),
              const SizedBox(height: 12),
              Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: adminLightGreen, borderRadius: BorderRadius.circular(15)), child: Row(children: [const Expanded(child: Text('Points to be credited', style: TextStyle(fontWeight: FontWeight.bold))), Text('$_previewPoints pts', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: adminDarkGreen))])),
              if (_pageError != null) ...[const SizedBox(height: 9), Text(_pageError!, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600))],
              const SizedBox(height: 18),
              SizedBox(height: 49, child: ElevatedButton.icon(onPressed: () => _approve(record), icon: const Icon(Icons.verified), label: const Text('Approve & Credit Points'), style: ElevatedButton.styleFrom(backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))))),
              const SizedBox(height: 9),
              SizedBox(height: 48, child: OutlinedButton.icon(onPressed: () => _reject(record), icon: const Icon(Icons.close), label: const Text('Reject Submission'), style: OutlinedButton.styleFrom(foregroundColor: Colors.red.shade700, side: BorderSide(color: Colors.red.shade200), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))))),
            ],
          )),
        );
      },
    );
  }

  Widget _detailCard(List<Widget> children) => Card(color: Colors.white, elevation: 0, child: Padding(padding: const EdgeInsets.all(14), child: Column(children: children)));
  Widget _detail(String label, String value) => Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 118, child: Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12))), Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)))]));
}

class _RejectReasonDialog extends StatefulWidget {
  const _RejectReasonDialog();
  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  final _controller = TextEditingController();
  String? _error;
  final _presets = const ['Blurry photo', 'Scale reading not visible', 'Weight mismatch', 'Wrong material'];

  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reject Submission'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Select a reason or enter your own explanation.', style: TextStyle(color: Colors.grey, fontSize: 12)),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 4, children: _presets.map((reason) => ActionChip(label: Text(reason, style: const TextStyle(fontSize: 11)), onPressed: () => setState(() { _controller.text = reason; _error = null; }))).toList()),
        const SizedBox(height: 10),
        TextField(controller: _controller, maxLines: 3, decoration: InputDecoration(hintText: 'Rejection reason', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 7), child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12))),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: () { if (_controller.text.trim().isEmpty) { setState(() => _error = 'A rejection reason is required.'); return; } Navigator.pop(context, _controller.text.trim()); }, style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white), child: const Text('Confirm Rejection')),
      ],
    );
  }
}


class _EvidenceFallback extends StatelessWidget {
  final String message;
  const _EvidenceFallback({required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: adminLightGreen,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.image_not_supported_outlined, size: 48, color: adminPrimaryGreen),
              const SizedBox(height: 10),
              const Text('Photo evidence unavailable', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 5),
              Text(message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
        ),
      ),
    );
  }
}
