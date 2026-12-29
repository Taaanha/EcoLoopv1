import 'package:material_ui/material_ui.dart';

import '../services/ecoloop_repository.dart';
import '../widgets/common.dart';
import '../widgets/impact_chart.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.repository,
    required this.onAddWaste,
    required this.onOpenTwin,
  });
  final EcoLoopRepository repository;
  final VoidCallback onAddWaste, onOpenTwin;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<Map<String, dynamic>> _future;
  @override
  void initState() {
    super.initState();
    _future = widget.repository.dashboard();
  }

  void _reload() => setState(() => _future = widget.repository.dashboard());

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const LoadingState();
      }
      if (snapshot.hasError) {
        return ErrorState(message: '${snapshot.error}', onRetry: _reload);
      }
      final data = snapshot.data!;
      final monthly = (data['monthly'] as List?) ?? const [];
      final recent = (data['recent'] as List?) ?? const [];
      return RefreshIndicator(
        onRefresh: () async => _reload(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 30),
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1050),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PageHeading(
                    kicker: 'Your collective progress',
                    title: 'Small actions. Lasting impact.',
                    subtitle: 'A clearer picture of what your community is keeping in the loop.',
                    action: Wrap(
                      spacing: 9,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: widget.onAddWaste,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Log a contribution'),
                        ),
                        OutlinedButton.icon(
                          onPressed: widget.onOpenTwin,
                          icon: const Icon(Icons.hub_outlined, size: 18),
                          label: const Text('Climate action twin'),
                        ),
                      ],
                    ),
                  ),
                  LayoutBuilder(
                    builder: (context, box) {
                      final columns = box.maxWidth > 760
                          ? 4
                          : box.maxWidth > 420
                          ? 2
                          : 2;
                      final width =
                          (box.maxWidth - (columns - 1) * 10) / columns;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          SizedBox(
                            width: width,
                            child: MetricCard(
                              label: 'Organic diverted',
                              value: _fixed(data['organic_diverted_kg']),
                              unit: 'kg',
                              icon: Icons.eco_outlined,
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: MetricCard(
                              label: 'Food rescued',
                              value: _fixed(data['food_rescued_kg']),
                              unit: 'kg',
                              icon: Icons.volunteer_activism_outlined,
                              tint: const Color(0xffffeee7),
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: MetricCard(
                              label: 'CO₂e avoided · est.',
                              value: _fixed(data['co2e_avoided_kg']),
                              unit: 'kg',
                              icon: Icons.co2_outlined,
                              tint: const Color(0xffe6f1ed),
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: MetricCard(
                              label: 'Contributions',
                              value: count(data['contributions']),
                              unit: '',
                              icon: Icons.groups_outlined,
                              tint: const Color(0xfff5f0dc),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 15),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(15, 15, 15, 9),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Waste diverted over time',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: forest,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Monthly contributions · kg',
                            style: TextStyle(color: muted, fontSize: 11),
                          ),
                          ImpactChart(items: monthly),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Recent contributions',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: forest,
                              fontSize: 16,
                            ),
                          ),
                          if (recent.isEmpty)
                            const EmptyState(
                              title: 'A fresh start',
                              message: 'Log a waste contribution to see your impact take shape.',
                            ),
                          ...recent
                              .take(4)
                              .map((row) => _RecentRow(row: row as Map)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const DemoEstimateNote(),
                  const SizedBox(height: 7),
                  Text(
                    '${data['mode'] ?? ''}',
                    style: const TextStyle(fontSize: 10, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  String _fixed(Object? value) =>
      (value is num ? value.toDouble() : double.tryParse('$value') ?? 0)
          .toStringAsFixed(1);
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.row});
  final Map row;
  @override
  Widget build(BuildContext context) {
    final category = '${row['category'] ?? 'Organic'}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: const Color(0xffeaf2e8),
        child: Icon(
          category == 'Recyclable' ? Icons.recycling : Icons.eco_outlined,
          color: forest,
          size: 19,
        ),
      ),
      title: Text(
        category,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
      subtitle: Text(
        '${row['description'] ?? ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: muted, fontSize: 11),
      ),
      trailing: Text(
        kg(row['weight_kg']),
        style: const TextStyle(fontWeight: FontWeight.w700, color: forest),
      ),
    );
  }
}
