import 'package:material_ui/material_ui.dart';

import '../models/recycle_record.dart';
import '../services/cyclo_repository.dart';
import '../services/firestore_cyclo_repository.dart';
import 'admin_edit_record_screen.dart';
import 'admin_verify_submission_screen.dart';
import 'admin_widgets.dart';

class AdminRecordsScreen extends StatefulWidget {
  final CycloRepository repository;
  final String adminName;
  final String initialFilter;

  const AdminRecordsScreen({
    super.key,
    required this.repository,
    required this.adminName,
    this.initialFilter = 'All',
  });

  @override
  State<AdminRecordsScreen> createState() => _AdminRecordsScreenState();
}

class _AdminRecordsScreenState extends State<AdminRecordsScreen> {
  final _searchController = TextEditingController();
  String _statusFilter = 'All';
  String _materialFilter = 'All';
  final List<String> _statusFilters = const ['All', 'Pending', 'Approved', 'Rejected'];

  @override
  void initState() {
    super.initState();
    _statusFilter = widget.initialFilter;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openRecord(RecycleRecord record) async {
    final page = record.isPending && widget.repository is! FirestoreCycloRepository
        ? AdminVerifySubmissionScreen(repository: widget.repository, recordId: record.id, adminName: widget.adminName)
        : AdminEditRecordScreen(repository: widget.repository, recordId: record.id, adminName: widget.adminName);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  List<RecycleRecord> _filteredRecords() {
    final query = _searchController.text.trim().toLowerCase();
    return widget.repository.records.where((record) {
      final statusMatches = _statusFilter == 'All' || record.status.toLowerCase() == _statusFilter.toLowerCase();
      final materialMatches = _materialFilter == 'All' || record.effectiveMaterial == _materialFilter;
      final queryMatches = query.isEmpty ||
          record.userName.toLowerCase().contains(query) ||
          record.userId.toLowerCase().contains(query) ||
          record.collectionPoint.toLowerCase().contains(query) ||
          record.material.toLowerCase().contains(query) ||
          record.effectiveMaterial.toLowerCase().contains(query) ||
          record.id.toLowerCase().contains(query);
      return statusMatches && materialMatches && queryMatches;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.repository,
      builder: (context, _) {
        final records = _filteredRecords();
        final pending = widget.repository.records.where((item) => item.isPending).length;
        final materials = ['All', ...widget.repository.materials.map((item) => item.name)];
        return Scaffold(
          backgroundColor: adminBackground,
          appBar: AppBar(
            title: const Text('All Submissions', style: TextStyle(fontWeight: FontWeight.bold)),
            backgroundColor: Colors.white,
            foregroundColor: adminPrimaryGreen,
            elevation: 0,
          ),
          body: AdminPageFrame(child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(child: Text('${widget.repository.records.length} total records', style: const TextStyle(fontWeight: FontWeight.bold, color: adminDarkGreen))),
                  if (pending > 0) AdminStatusPill(status: '$pending Pending'),
                ],
              ),
              const SizedBox(height: 13),
              TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search user, ID, centre or material',
                  prefixIcon: const Icon(Icons.search, color: adminPrimaryGreen),
                  suffixIcon: _searchController.text.isEmpty ? null : IconButton(onPressed: () { _searchController.clear(); setState(() {}); }, icon: const Icon(Icons.close)),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 13),
              const Text('Status', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: _statusFilters.map((filter) => Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: ChoiceChip(
                    label: Text(filter == 'Pending' ? 'Pending Admin Verification' : filter),
                    selected: _statusFilter == filter,
                    selectedColor: adminLightGreen,
                    onSelected: (_) => setState(() => _statusFilter = filter),
                    side: BorderSide(color: _statusFilter == filter ? adminPrimaryGreen : Colors.black12),
                    labelStyle: TextStyle(color: _statusFilter == filter ? adminDarkGreen : Colors.black87, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                )).toList()),
              ),
              const SizedBox(height: 9),
              const Text('Material', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: materials.map((material) => Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: FilterChip(
                    label: Text(material),
                    selected: _materialFilter == material,
                    onSelected: (_) => setState(() => _materialFilter = material),
                    selectedColor: adminLightGreen,
                    side: BorderSide(color: _materialFilter == material ? adminPrimaryGreen : Colors.black12),
                  ),
                )).toList()),
              ),
              const SizedBox(height: 12),
              if (records.isEmpty)
                const AdminEmptyState(title: 'No submissions found', message: 'Try another status, material or search term.')
              else
                ...records.map((record) => _SubmissionCard(record: record, onTap: () => _openRecord(record))),
            ],
          )),
        );
      },
    );
  }
}

class _SubmissionCard extends StatelessWidget {
  final RecycleRecord record;
  final VoidCallback onTap;
  const _SubmissionCard({required this.record, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final date = record.date;
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 11),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(backgroundColor: adminLightGreen, child: const Icon(Icons.recycling, color: adminPrimaryGreen)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(record.userName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text('${record.userId} • ${record.id}', style: const TextStyle(color: Colors.grey, fontSize: 10)),
                    ]),
                  ),
                  AdminStatusPill(status: record.status),
                ],
              ),
              const SizedBox(height: 12),
              Text(record.collectionPoint, style: const TextStyle(fontSize: 12, color: Colors.black87)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _cardData(Icons.category_outlined, record.effectiveMaterial),
                  _cardData(Icons.scale_outlined, '${record.effectiveWeight.toStringAsFixed(1)} kg'),
                  _cardData(Icons.stars_outlined, '${record.isApproved ? record.effectivePoints : record.isRejected ? 0 : record.points} ${record.isPending ? 'est. pts' : 'pts'}'),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(record.hasEvidence ? Icons.image_outlined : Icons.image_not_supported_outlined, size: 16, color: Colors.grey.shade600),
                  const SizedBox(width: 5),
                  Text(record.hasEvidence ? 'Photo evidence attached' : 'Placeholder / no photo bytes', style: const TextStyle(color: Colors.grey, fontSize: 11)),
                  const Spacer(),
                  Text('${date.day}/${date.month}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}', style: const TextStyle(color: Colors.grey, fontSize: 10)),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right, size: 18),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cardData(IconData icon, String text) => Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 15, color: adminPrimaryGreen), const SizedBox(width: 4), Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))]);
}
