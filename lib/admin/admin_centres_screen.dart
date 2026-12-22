import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/collection_point.dart';
import '../services/cyclo_repository.dart';
import 'admin_widgets.dart';

class AdminCentresScreen extends StatelessWidget {
  final CycloRepository repository;
  const AdminCentresScreen({super.key, required this.repository});

  Future<void> _editCentre(BuildContext context, {CollectionPoint? centre}) async {
    final result = await showDialog<CollectionPoint>(
      context: context,
      builder: (_) => _CentreFormDialog(existing: centre, materials: repository.materials.map((item) => item.name).toList()),
    );
    if (result == null || !context.mounted) return;
    try {
      if (centre == null) {
        await repository.createCentre(result);
      } else {
        await repository.updateCentre(result);
      }
      if (!context.mounted) return;
      showAdminMessage(context, centre == null ? 'Recycling centre added.' : 'Recycling centre updated.');
    } catch (error) {
      if (!context.mounted) return;
      showAdminMessage(context, error.toString().replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  Future<void> _deleteCentre(BuildContext context, CollectionPoint centre) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Recycling Centre?'),
        content: Text('Remove ${centre.name}? A centre linked to existing submissions cannot be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await repository.deleteCentre(centre.id);
      if (!context.mounted) return;
      showAdminMessage(context, 'Recycling centre deleted.');
    } catch (error) {
      if (!context.mounted) return;
      showAdminMessage(context, error.toString().replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  Future<void> _openMap(BuildContext context, CollectionPoint centre) async {
    try {
      final uri = Uri.parse(centre.mapUrl);
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && context.mounted) showAdminMessage(context, 'Unable to open the map link.', isError: true);
    } catch (error) {
      if (context.mounted) showAdminMessage(context, 'Unable to open map: $error', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: repository,
      builder: (context, _) => Scaffold(
        backgroundColor: adminBackground,
        appBar: AppBar(title: const Text('Recycling Centres', style: TextStyle(fontWeight: FontWeight.bold)), backgroundColor: Colors.white, foregroundColor: adminPrimaryGreen, elevation: 0),
        floatingActionButton: FloatingActionButton.extended(onPressed: () => _editCentre(context), backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white, icon: const Icon(Icons.add_location_alt_outlined), label: const Text('Add Centre')),
        body: AdminPageFrame(child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const AdminPageHeading(title: 'Collection point management', subtitle: 'Add, update or remove locations shown in the User Locations tab and submission dropdown.'),
            if (repository.centres.isEmpty)
              const AdminEmptyState(title: 'No centres yet', message: 'Add a recycling centre to make it available to users.', icon: Icons.location_off_outlined)
            else
              ...repository.centres.map((centre) => Card(
                color: Colors.white,
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const CircleAvatar(backgroundColor: adminLightGreen, child: Icon(Icons.recycling, color: adminPrimaryGreen)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(centre.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
                      PopupMenuButton<String>(onSelected: (value) { if (value == 'edit') _editCentre(context, centre: centre); if (value == 'delete') _deleteCentre(context, centre); }, itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('Edit')), PopupMenuItem(value: 'delete', child: Text('Delete'))]),
                    ]),
                    const SizedBox(height: 9),
                    Text(centre.address, style: const TextStyle(fontSize: 12)),
                    const SizedBox(height: 6),
                    Text('Hours: ${centre.hours}', style: const TextStyle(color: Colors.grey, fontSize: 11)),
                    const SizedBox(height: 6),
                    Text('Accepted: ${centre.acceptedMaterials.join(', ')}', style: const TextStyle(color: Colors.grey, fontSize: 11)),
                    const SizedBox(height: 6),
                    Text(centre.latitude != null && centre.longitude != null ? 'GPS: ${centre.latitude!.toStringAsFixed(6)}, ${centre.longitude!.toStringAsFixed(6)}' : 'GPS coordinates not set', style: const TextStyle(color: Colors.grey, fontSize: 11)),
                    const SizedBox(height: 10),
                    Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => _openMap(context, centre), icon: const Icon(Icons.map_outlined), label: const Text('Preview Map'))),
                  ]),
                ),
              )),
            const SizedBox(height: 55),
          ],
        )),
      ),
    );
  }
}

class _CentreFormDialog extends StatefulWidget {
  final CollectionPoint? existing;
  final List<String> materials;
  const _CentreFormDialog({required this.existing, required this.materials});

  @override
  State<_CentreFormDialog> createState() => _CentreFormDialogState();
}

class _CentreFormDialogState extends State<_CentreFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _address;
  late final TextEditingController _hours;
  late final TextEditingController _note;
  late final TextEditingController _latitude;
  late final TextEditingController _longitude;
  late List<String> _accepted;
  String? _locationMessage;
  bool _loadingGps = false;

  @override
  void initState() {
    super.initState();
    final item = widget.existing;
    _name = TextEditingController(text: item?.name ?? '');
    _address = TextEditingController(text: item?.address ?? '');
    _hours = TextEditingController(text: item?.hours ?? '');
    _note = TextEditingController(text: item?.note ?? '');
    _latitude = TextEditingController(text: item?.latitude?.toString() ?? '');
    _longitude = TextEditingController(text: item?.longitude?.toString() ?? '');
    _accepted = List.of(item?.acceptedMaterials ?? widget.materials);
  }

  @override
  void dispose() {
    _name.dispose(); _address.dispose(); _hours.dispose(); _note.dispose(); _latitude.dispose(); _longitude.dispose();
    super.dispose();
  }

  Future<void> _getGps() async {
    setState(() { _loadingGps = true; _locationMessage = null; });
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) throw StateError('Location services are disabled on this device.');
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw StateError('Location permission was denied. You can enter coordinates manually.');
      }
      final position = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
      if (!mounted) return;
      _latitude.text = position.latitude.toStringAsFixed(6);
      _longitude.text = position.longitude.toStringAsFixed(6);
      setState(() => _locationMessage = 'Current device coordinates added.');
    } on UnsupportedError {
      if (mounted) {
        setState(() => _locationMessage = 'GPS is not supported on this platform. Enter coordinates manually.');
      }
    } catch (error) {
      if (mounted) setState(() => _locationMessage = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _loadingGps = false);
    }
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    if (_accepted.isEmpty) {
      setState(() => _locationMessage = 'Select at least one accepted material.');
      return;
    }
    final latText = _latitude.text.trim();
    final lngText = _longitude.text.trim();
    double? lat;
    double? lng;
    if (latText.isNotEmpty || lngText.isNotEmpty) {
      lat = double.tryParse(latText);
      lng = double.tryParse(lngText);
      if (lat == null || lng == null || !lat.isFinite || !lng.isFinite || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
        setState(() => _locationMessage = 'Enter valid coordinates (latitude −90 to 90, longitude −180 to 180).');
        return;
      }
    }
    Navigator.pop(context, CollectionPoint(
      id: widget.existing?.id ?? '',
      name: _name.text.trim(),
      address: _address.text.trim(),
      hours: _hours.text.trim().isEmpty ? 'Please contact the centre for current operating hours.' : _hours.text.trim(),
      note: _note.text.trim(),
      latitude: lat,
      longitude: lng,
      acceptedMaterials: _accepted,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add Recycling Centre' : 'Edit Recycling Centre'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _field(_name, 'Centre name', required: true),
            _field(_address, 'Address', required: true),
            _field(_hours, 'Operating hours'),
            _field(_note, 'Notes'),
            const SizedBox(height: 10),
            const Text('Accepted materials', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
            Wrap(spacing: 5, children: widget.materials.map((material) => FilterChip(label: Text(material), selected: _accepted.contains(material), onSelected: (selected) => setState(() { if (selected) { _accepted.add(material); } else { _accepted.remove(material); } }))).toList()),
            const SizedBox(height: 10),
            const Text('GPS coordinates (optional)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
            const SizedBox(height: 6),
            Row(children: [Expanded(child: _field(_latitude, 'Latitude')), const SizedBox(width: 8), Expanded(child: _field(_longitude, 'Longitude'))]),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _loadingGps ? null : _getGps, icon: _loadingGps ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location), label: const Text('Use Current GPS Location'))),
            if (_locationMessage != null) Padding(padding: const EdgeInsets.only(top: 5), child: Text(_locationMessage!, style: const TextStyle(fontSize: 11, color: Colors.grey))),
          ])),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: _save, style: ElevatedButton.styleFrom(backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white), child: const Text('Save Centre')),
      ],
    );
  }

  Widget _field(TextEditingController controller, String label, {bool required = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label, isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
      validator: required ? (value) => value == null || value.trim().isEmpty ? '$label is required.' : null : null,
    ),
  );
}
