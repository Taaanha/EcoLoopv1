import 'package:material_ui/material_ui.dart';

import '../services/ecoloop_repository.dart';
import '../widgets/common.dart';

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({
    super.key,
    required this.repository,
    required this.onChanged,
  });
  final EcoLoopRepository repository;
  final VoidCallback onChanged;
  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  late Future<Map<String, dynamic>> _future;
  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Map<String, dynamic>> _load() async {
    final results = await Future.wait([
      widget.repository.dashboard(),
      widget.repository.activity(),
    ]);
    return {'dashboard': results[0], 'activity': results[1]};
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _openRescue() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => _RescueDialog(repository: widget.repository),
    );
    if (result == true && mounted) {
      _reload();
      widget.onChanged();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const LoadingState(label: 'Loading community activity…');
      }
      if (snapshot.hasError) {
        return ErrorState(message: '${snapshot.error}', onRetry: _reload);
      }
      final data = snapshot.data!['dashboard'] as Map<String, dynamic>;
      final rows =
          (snapshot.data!['activity'] as Map<String, dynamic>)['items']
              as List? ??
          const [];
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          PageHeading(
            kicker: 'People powering the loop',
            title: 'Better, together.',
            subtitle: widget.repository.isRemote
                ? 'Your private progress and privacy-safe community achievements.'
                : 'Community-scale progress from local demo data.',
            action: FilledButton.icon(
              onPressed: _openRescue,
              icon: const Icon(Icons.volunteer_activism_outlined),
              label: const Text('Log food rescue'),
            ),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _CommunityMetric(
                title: widget.repository.isRemote
                    ? 'Your contributions'
                    : 'Community contributions',
                value: count(data['contributions']),
              ),
              _CommunityMetric(
                title: widget.repository.isRemote
                    ? 'Your food rescued'
                    : 'Food rescued',
                value: kg(data['food_rescued_kg']),
              ),
              _CommunityMetric(
                title: widget.repository.isRemote
                    ? 'Your estimated CO₂e'
                    : 'Estimated CO₂e avoided',
                value: kg(data['co2e_avoided_kg']),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.repository.isRemote
                        ? 'Community achievements'
                        : 'Community activity',
                    style: TextStyle(
                      color: forest,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (rows.isEmpty)
                    const EmptyState(
                      title: 'No activity to show yet',
                      message:
                          'Make a contribution to start the community story.',
                    ),
                  ...rows.take(24).map((raw) {
                    final row = Map<String, dynamic>.from(raw as Map);
                    return _ActivityRow(row: row);
                  }),
                ],
              ),
            ),
          ),
          if (widget.repository.isRemote) ...[
            const SizedBox(height: 11),
            const Text(
              'Signed-in accounts only see their own activity here. Shared community statistics come from privacy-safe monthly aggregates.',
              style: TextStyle(color: muted, fontSize: 10, height: 1.4),
            ),
          ],
        ],
      );
    },
  );
}

class _CommunityMetric extends StatelessWidget {
  const _CommunityMetric({required this.title, required this.value});
  final String title, value;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 190,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(color: muted, fontSize: 10)),
            const SizedBox(height: 7),
            Text(
              value,
              style: const TextStyle(
                color: forest,
                fontWeight: FontWeight.w800,
                fontSize: 19,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.row});
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context) {
    final achievement = row['kind'] == 'achievement';
    final date = DateTime.tryParse('${row['created_at'] ?? ''}');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: const Color(0xffeaf2e8),
        child: Icon(
          achievement
              ? Icons.emoji_events_outlined
              : row['kind'] == 'rescue'
              ? Icons.volunteer_activism_outlined
              : Icons.eco_outlined,
          color: forest,
          size: 18,
        ),
      ),
      title: Text(
        '${row['label'] ?? 'Community impact'}',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
      subtitle: Text(
        '${row['detail'] ?? ''}',
        style: const TextStyle(color: muted, fontSize: 11),
      ),
      trailing: date == null
          ? null
          : Text(
              '${date.month}/${date.day}',
              style: const TextStyle(color: muted, fontSize: 10),
            ),
    );
  }
}

class _RescueDialog extends StatefulWidget {
  const _RescueDialog({required this.repository});
  final EcoLoopRepository repository;
  @override
  State<_RescueDialog> createState() => _RescueDialogState();
}

class _RescueDialogState extends State<_RescueDialog> {
  final _form = GlobalKey<FormState>();
  final _weight = TextEditingController();
  final _description = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _weight.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.addFoodRescue(
        weightKg: double.parse(_weight.text),
        description: _description.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rescue good food'),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _weight,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Weight (kg)'),
            validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0
                ? 'Enter a positive weight'
                : null,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _description,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'What was shared?'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xffa33b31), fontSize: 11),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy ? null : _save,
        child: Text(_busy ? 'Saving…' : 'Save'),
      ),
    ],
  );
}
