import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

class ImpactChart extends StatelessWidget {
  const ImpactChart({super.key, required this.items});
  final List<dynamic> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(22),
        child: Text(
          'Add a contribution to start a monthly trend.',
          style: TextStyle(color: muted),
        ),
      );
    }
    final values = items.take(8).toList();
    final spots = <FlSpot>[];
    for (var i = 0; i < values.length; i++) {
      final row = values[i] as Map;
      final raw = row['diverted_kg'];
      spots.add(
        FlSpot(
          i.toDouble(),
          raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0,
        ),
      );
    }
    final maxY =
        spots.map((p) => p.y).fold<double>(1, (a, b) => a > b ? a : b) * 1.2;
    return SizedBox(
      height: 205,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: maxY,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: maxY / 4,
            getDrawingHorizontalLine: (_) =>
                const FlLine(color: Color(0xffedf0eb), strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 31,
                getTitlesWidget: (value, meta) => Text(
                  value.toStringAsFixed(0),
                  style: const TextStyle(fontSize: 9, color: muted),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 1,
                getTitlesWidget: (value, meta) {
                  final i = value.toInt();
                  if (i < 0 || i >= values.length) {
                    return const SizedBox.shrink();
                  }
                  final month = '${(values[i] as Map)['month'] ?? ''}';
                  return Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Text(
                      month.length >= 7 ? month.substring(5) : '${i + 1}',
                      style: const TextStyle(fontSize: 9, color: muted),
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              color: const Color(0xff3c7853),
              barWidth: 3,
              dotData: const FlDotData(show: true),
              belowBarData: BarAreaData(
                show: true,
                color: const Color(0xffdfeadd).withValues(alpha: .48),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
