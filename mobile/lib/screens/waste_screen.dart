import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../services/ecoloop_repository.dart';
import '../widgets/common.dart';

class WasteScreen extends StatefulWidget {
  const WasteScreen({
    super.key,
    required this.repository,
    required this.onSaved,
  });
  final EcoLoopRepository repository;
  final VoidCallback onSaved;

  @override
  State<WasteScreen> createState() => _WasteScreenState();
}

class _WasteScreenState extends State<WasteScreen> {
  final _form = GlobalKey<FormState>();
  final _weight = TextEditingController();
  final _description = TextEditingController();
  final _zone = TextEditingController(),
      _latitude = TextEditingController(),
      _longitude = TextEditingController();
  final _picker = ImagePicker();
  String _category = 'Organic';
  XFile? _image;
  bool _busy = false;
  bool _classifying = false;
  bool _categoryConfirmed = false;
  Map<String, dynamic>? _classification;
  String? _classificationError;
  String? _message;

  @override
  void dispose() {
    _weight.dispose();
    _description.dispose();
    _zone.dispose();
    _latitude.dispose();
    _longitude.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1800,
        maxHeight: 1800,
      );
      if (file == null) return;
      if (await file.length() > 5 * 1024 * 1024) {
        setState(() => _message = 'Choose an image smaller than 5 MB.');
        return;
      }
      setState(() {
        _image = file;
        _classification = null;
        _classificationError = null;
        _categoryConfirmed = false;
        _message = null;
        _classifying = true;
      });
      try {
        final prediction = await widget.repository.classifyWasteImage(
          image: await file.readAsBytes(),
          filename: file.name,
        );
        if (mounted) setState(() => _classification = prediction);
      } catch (e) {
        if (mounted) setState(() => _classificationError = '$e');
      } finally {
        if (mounted) setState(() => _classifying = false);
      }
    } catch (_) {
      setState(
        () => _message = 'Could not open the image picker on this device.',
      );
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if ((_classification != null || _classificationError != null) &&
        !_categoryConfirmed) {
      setState(
        () => _message = 'Confirm the mapped category or choose a category manually before saving.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.repository.submitWaste(
        category: _category,
        weightKg: double.parse(_weight.text),
        description: _description.text.trim(),
        communityZone: _zone.text.trim().isEmpty ? null : _zone.text.trim(),
        latitude: _latitude.text.trim().isEmpty
            ? null
            : double.parse(_latitude.text),
        longitude: _longitude.text.trim().isEmpty
            ? null
            : double.parse(_longitude.text),
        image: _image == null ? null : await _image!.readAsBytes(),
        filename: _image?.name,
        mimeType: _image?.mimeType,
        aiClassification: _classification,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Contribution saved. Your impact has been updated.'),
        ),
      );
      _weight.clear();
      _description.clear();
      _zone.clear();
      _latitude.clear();
      _longitude.clear();
      setState(() {
        _image = null;
        _classification = null;
        _classificationError = null;
        _categoryConfirmed = false;
      });
      widget.onSaved();
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _chooseCategory(String category) {
    setState(() {
      _category = category;
      if (_classification != null || _classificationError != null) {
        _categoryConfirmed = true;
      }
      _message = null;
    });
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      const PageHeading(
        kicker: 'Waste intelligence',
        title: 'Make waste matter.',
        subtitle: 'Log a contribution to calculate an estimated environmental impact.',
      ),
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Waste category',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: forest,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 9,
                      runSpacing: 8,
                      children: [
                        _CategoryChip(
                          label: 'Organic',
                          icon: Icons.eco_outlined,
                          selected: _category == 'Organic',
                          onTap: () => _chooseCategory('Organic'),
                        ),
                        _CategoryChip(
                          label: 'Recyclable',
                          icon: Icons.recycling_outlined,
                          selected: _category == 'Recyclable',
                          onTap: () => _chooseCategory('Recyclable'),
                        ),
                        _CategoryChip(
                          label: 'Non-recyclable',
                          icon: Icons.delete_outline,
                          selected: _category == 'Non-recyclable',
                          onTap: () => _chooseCategory('Non-recyclable'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    TextFormField(
                      controller: _weight,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Weight (kg)',
                        prefixIcon: Icon(Icons.scale_outlined),
                        hintText: 'e.g. 1.5',
                      ),
                      validator: (v) {
                        final n = double.tryParse(v ?? '');
                        return n == null || n <= 0
                            ? 'Enter a weight greater than zero'
                            : null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _description,
                      maxLength: 500,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Description',
                        prefixIcon: Icon(Icons.notes_outlined),
                        hintText: 'What did you divert?',
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Optional hotspot location',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: forest,
                      ),
                    ),
                    TextFormField(
                      controller: _zone,
                      decoration: const InputDecoration(
                        labelText: 'Community zone name',
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _latitude,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Latitude (-90 to 90)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _longitude,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Longitude (-180 to 180)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _busy || _classifying
                              ? null
                              : () => _pick(ImageSource.gallery),
                          icon: const Icon(Icons.add_photo_alternate_outlined),
                          label: Text(
                            _image == null
                                ? 'Choose a photo'
                                : 'Choose another photo',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy || _classifying
                              ? null
                              : () => _pick(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: const Text('Take photo'),
                        ),
                      ],
                    ),
                    if (_image != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 7),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.image_outlined,
                              size: 17,
                              color: forest,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                _image!.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              onPressed: () => setState(() {
                                _image = null;
                                _classification = null;
                                _classificationError = null;
                                _categoryConfirmed = false;
                              }),
                              icon: const Icon(Icons.close, size: 18),
                            ),
                          ],
                        ),
                      ),
                    if (_classifying)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(),
                      ),
                    if (_classifying)
                      const Padding(
                        padding: EdgeInsets.only(top: 5),
                        child: Text(
                          'Analyzing photo. The model downloads on the first request.',
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                      ),
                    if (_classification != null)
                      _ClassificationCard(
                        result: _classification!,
                        selectedCategory: _category,
                        confirmed: _categoryConfirmed,
                        onConfirmSuggestion: () {
                          final suggestion =
                              _classification?['ecoloop_category'];
                          if (suggestion is String) _chooseCategory(suggestion);
                        },
                      ),
                    if (_classificationError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'AI prediction unavailable: $_classificationError Choose a category manually to continue.',
                          style: const TextStyle(
                            color: Color(0xff8b6336),
                            fontSize: 11,
                          ),
                        ),
                      ),
                    if (_message != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _message!,
                          style: const TextStyle(color: Color(0xffa33b31)),
                        ),
                      ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed:
                            _busy ||
                                _classifying ||
                                ((_classification != null ||
                                        _classificationError != null) &&
                                    !_categoryConfirmed)
                            ? null
                            : _submit,
                        icon: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.add_task),
                        label: Text(_busy ? 'Saving…' : 'Save contribution'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label),
    avatar: Icon(icon, size: 17),
    selected: selected,
    onSelected: (_) => onTap(),
  );
}

class _ClassificationCard extends StatelessWidget {
  const _ClassificationCard({
    required this.result,
    required this.selectedCategory,
    required this.confirmed,
    required this.onConfirmSuggestion,
  });
  final Map<String, dynamic> result;
  final String selectedCategory;
  final bool confirmed;
  final VoidCallback onConfirmSuggestion;

  @override
  Widget build(BuildContext context) {
    final prediction = '${result['model_category'] ?? 'Unknown'}';
    final confidence = result['confidence'] is num
        ? (result['confidence'] as num).toDouble()
        : 0.0;
    final suggestion = result['ecoloop_category'];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfff3f7f1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'AI photo prediction',
            style: TextStyle(color: forest, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            '$prediction · ${(confidence * 100).toStringAsFixed(1)}% confidence',
            style: const TextStyle(fontSize: 12),
          ),
          if (suggestion is String) ...[
            Text(
              'Suggested EcoLoop category: $suggestion',
              style: const TextStyle(fontSize: 11, color: muted),
            ),
            if (!confirmed || selectedCategory != suggestion)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onConfirmSuggestion,
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text('Confirm $suggestion'),
                ),
              )
            else
              const Text(
                'Category confirmed. You can still correct it above.',
                style: TextStyle(fontSize: 11, color: forest),
              ),
          ] else if (confirmed)
            Text(
              'Manual category confirmed: $selectedCategory',
              style: const TextStyle(fontSize: 11, color: forest),
            )
          else
            const Text(
              'No direct EcoLoop category mapping. Choose and confirm one of the categories above.',
              style: TextStyle(fontSize: 11, color: Color(0xff8b6336)),
            ),
        ],
      ),
    );
  }
}
