import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/ecoloop_repository.dart';
import '../widgets/common.dart';

class ClimateScreen extends StatefulWidget {
  const ClimateScreen({super.key, required this.repository});
  final EcoLoopRepository repository;
  @override
  State<ClimateScreen> createState() => _ClimateScreenState();
}

class _ClimateScreenState extends State<ClimateScreen> {
  late Future<Map<String, dynamic>> _twin, _hotspots, _recommendations;
  double _organic = 20, _rescue = 20, _compost = 20;
  Map<String, dynamic>? _scenario;
  bool _busy = false;
  String? _error;
  Timer? _debounce;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _twin = widget.repository.climateTwin();
    _hotspots = widget.repository.hotspots();
    _recommendations = widget.repository.recommendations();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _simulate();
    });
  }

  void _changed(void Function() update) {
    setState(update);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _simulate);
  }

  Future<void> _simulate() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.repository.simulate(
        organicIncrease: _organic,
        rescueIncrease: _rescue,
        compostIncrease: _compost,
      );
      if (mounted) setState(() => _scenario = result);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      const PageHeading(
        kicker: 'Climate action twin',
        title: 'Explore a greener path.',
        subtitle: 'Model local action against your current recorded baseline.',
      ),
      FutureBuilder<Map<String, dynamic>>(
        future: _twin,
        builder: (context, s) {
          if (s.connectionState == ConnectionState.waiting) {
            return const Card(
              child: LoadingState(label: 'Building your action twin…'),
            );
          }
          if (s.hasError) {
            return ErrorState(
              message: '${s.error}',
              onRetry: () =>
                  setState(() => _twin = widget.repository.climateTwin()),
            );
          }
          final d = Map<String, dynamic>.from(
            s.data?['baseline'] as Map? ?? {},
          );
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Current community baseline',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: forest,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _TwinStat(
                        label: 'Organic diverted',
                        value: kg(d['organic_diverted_kg']),
                      ),
                      _TwinStat(
                        label: 'Food rescued',
                        value: kg(d['food_rescued_kg']),
                      ),
                      _TwinStat(
                        label: 'Estimated CO₂e',
                        value: kg(d['co2e_avoided_kg']),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'What-if simulator',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: forest,
                  fontSize: 15,
                ),
              ),
              const Text(
                'Adjust each intervention; results recalculate automatically using 800 seeded Monte Carlo iterations.',
                style: TextStyle(fontSize: 11, color: muted),
              ),
              _Slider(
                label: 'Organic diversion increase',
                value: _organic,
                onChanged: (v) => _changed(() => _organic = v),
              ),
              _Slider(
                label: 'Food rescue increase',
                value: _rescue,
                onChanged: (v) => _changed(() => _rescue = v),
              ),
              _Slider(
                label: 'Compost participation increase',
                value: _compost,
                onChanged: (v) => _changed(() => _compost = v),
              ),
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: Color(0xffa33b31))),
              if (_scenario case final r?) _ScenarioResult(data: r),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      FutureBuilder<Map<String, dynamic>>(
        future: _recommendations,
        builder: (context, s) {
          if (s.connectionState == ConnectionState.waiting) {
            return const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: LinearProgressIndicator(),
              ),
            );
          }
          if (s.hasError) {
            return Card(
              child: ListTile(
                title: const Text('Recommendations unavailable'),
                subtitle: Text('${s.error}'),
              ),
            );
          }
          final items = (s.data?['items'] as List?) ?? const [];
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Explainable actions',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: forest,
                    ),
                  ),
                  ...items.map((x) {
                    final m = Map<String, dynamic>.from(x as Map);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.lightbulb_outline,
                        color: Color(0xff779252),
                      ),
                      title: Text('${m['title']}'),
                      subtitle: Text('${m['reason']}'),
                    );
                  }),
                ],
              ),
            ),
          );
        },
      ),
      const SizedBox(height: 12),
      FutureBuilder<Map<String, dynamic>>(
        future: _hotspots,
        builder: (context, s) {
          if (s.connectionState == ConnectionState.waiting) {
            return const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: LinearProgressIndicator(),
              ),
            );
          }
          if (s.hasError) {
            return ErrorState(
              message: '${s.error}',
              onRetry: () =>
                  setState(() => _hotspots = widget.repository.hotspots()),
            );
          }
          final items = (s.data?['items'] as List?) ?? const [];
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Hotspot rankings',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: forest,
                    ),
                  ),
                  Text(
                    '${s.data?['scope'] ?? 'Community aggregate'}',
                    style: const TextStyle(color: muted, fontSize: 10),
                  ),
                  if (items.isEmpty)
                    const EmptyState(
                      title: 'No ranked hotspots yet',
                      message: 'Add mapped organic contributions to build a ranking.',
                    ),
                  ...items.asMap().entries.map((entry) {
                    final row = Map<String, dynamic>.from(entry.value as Map);
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 15,
                        child: Text('${entry.key + 1}'),
                      ),
                      title: Text('${row['zone_name'] ?? 'Community area'}'),
                      subtitle: Text(
                        '${row['intervention_priority'] ?? ''} · score ${row['priority_score'] ?? '—'} · ${count(row['submission_count'])} submissions\n${row['ranking_explanation'] ?? ''}',
                      ),
                      isThreeLine: true,
                      trailing: Text(
                        kg(row['total_organic_waste_kg']),
                        style: const TextStyle(
                          color: forest,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          );
        },
      ),
      const SizedBox(height: 10),
      const DemoEstimateNote(),
    ],
  );
}

class _TwinStat extends StatelessWidget {
  const _TwinStat({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Container(
    width: 160,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xfff4f7f2),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: muted, fontSize: 10)),
        const SizedBox(height: 5),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: forest,
            fontSize: 16,
          ),
        ),
      ],
    ),
  );
}

class _Slider extends StatelessWidget {
  const _Slider({
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 11, color: muted),
            ),
          ),
          Text(
            '${value.round()}%',
            style: const TextStyle(color: forest, fontWeight: FontWeight.w700),
          ),
        ],
      ),
      Slider(
        value: value,
        min: 0,
        max: 100,
        divisions: 100,
        onChanged: onChanged,
      ),
    ],
  );
}

class _ScenarioResult extends StatelessWidget {
  const _ScenarioResult({required this.data});
  final Map<String, dynamic> data;
  @override
  Widget build(BuildContext context) {
    final b = Map<String, dynamic>.from(data['baseline'] as Map? ?? {});
    final s = Map<String, dynamic>.from(data['scenario'] as Map? ?? {});
    final u = Map<String, dynamic>.from(data['uncertainty'] as Map? ?? {});
    final c = Map<String, dynamic>.from(u['co2e_scenario_kg'] as Map? ?? {});
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xfff3f7f1),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Baseline → scenario',
            style: TextStyle(color: forest, fontWeight: FontWeight.w700),
          ),
          Text(
            'Organic diverted: ${kg(b['organic_diverted_kg'])} → ${kg(s['organic_diverted_kg'])}',
          ),
          Text(
            'Food rescued: ${kg(b['food_rescued_kg'])} → ${kg(s['food_rescued_kg'])}',
          ),
          Text(
            'Estimated CO₂e scenario: P10 ${kg(c['p10'])} · P50 ${kg(c['p50'])} · P90 ${kg(c['p90'])}',
            style: const TextStyle(fontWeight: FontWeight.w700, color: forest),
          ),
          const SizedBox(height: 5),
          Text(
            '${data['iterations']} iterations · deterministic seed ${data['seed']}',
            style: const TextStyle(fontSize: 10, color: muted),
          ),
          Text(
            '${data['assumptions']}',
            style: const TextStyle(fontSize: 10, color: muted, height: 1.35),
          ),
        ],
      ),
    );
  }
}
