import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../services/ecoloop_repository.dart';
import '../widgets/common.dart';
import '../widgets/impact_chart.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key, required this.repository});
  final EcoLoopRepository repository;
  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  late Future<Map<String, dynamic>> _future;
  @override
  void initState() {
    super.initState();
    _future = widget.repository.analytics();
  }

  void _retry() => setState(() => _future = widget.repository.analytics());

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const LoadingState(label: 'Gathering community insights…');
      }
      if (snapshot.hasError) {
        return ErrorState(message: '${snapshot.error}', onRetry: _retry);
      }
      final data = snapshot.data!;
      final categories = Map<String, dynamic>.from(
        data['categories'] as Map? ?? {},
      );
      final monthly = (data['monthly'] as List?) ?? const [];
      final colors = [
        const Color(0xff5f8a65),
        const Color(0xffabc894),
        const Color(0xffe4b99c),
      ];
      final values = categories.values
          .map((v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0)
          .toList();
      final total = values.fold<double>(0, (a, b) => a + b);
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const PageHeading(
            kicker: 'The numbers behind the change',
            title: 'Progress, in perspective.',
            subtitle: 'Explore the collective impact from contributions in your account.',
          ),
          LayoutBuilder(
            builder: (context, box) {
              final horizontal = box.maxWidth > 700;
              final pie = _Panel(
                title: 'Waste category mix',
                subtitle: 'Diverted by material',
                child: total == 0
                    ? const EmptyState(
                        title: 'No waste data yet',
                        message: 'A waste contribution will appear in this breakdown.',
                      )
                    : Column(
                        children: [
                          SizedBox(
                            height: 185,
                            child: PieChart(
                              PieChartData(
                                centerSpaceRadius: 48,
                                sectionsSpace: 3,
                                sections: List.generate(
                                  values.length,
                                  (i) => PieChartSectionData(
                                    value: values[i] <= 0 ? 0.0001 : values[i],
                                    color: colors[i % colors.length],
                                    radius: 25,
                                    showTitle: false,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          ...categories.entries.toList().asMap().entries.map(
                            (entry) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Container(
                                    width: 9,
                                    height: 9,
                                    decoration: BoxDecoration(
                                      color: colors[entry.key % colors.length],
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      entry.value.key,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    kg(entry.value.value),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: forest,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
              );
              final trend = _Panel(
                title: 'Monthly diversion',
                subtitle: 'Waste plus food rescued · kg',
                child: ImpactChart(items: monthly),
              );
              if (horizontal) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: pie),
                    const SizedBox(width: 12),
                    Expanded(child: trend),
                  ],
                );
              }
              return Column(children: [pie, trend]);
            },
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Estimated emissions avoided',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: forest,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    kg(data['co2e_avoided_kg']),
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w800,
                      color: forest,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const DemoEstimateNote(),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.subtitle,
    required this.child,
  });
  final String title, subtitle;
  final Widget child;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: forest,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(color: muted, fontSize: 11)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}
