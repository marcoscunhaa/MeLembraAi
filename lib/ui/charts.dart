import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';

const TextStyle _axisStyle = TextStyle(fontSize: 10.5, color: Color(0xFF78909C));

/// Linha de preços ao longo do tempo. Precisa de pelo menos 2 pontos.
class PriceLineChart extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final double height;

  const PriceLineChart({
    super.key,
    required this.values,
    required this.labels,
    this.height = 190,
  });

  @override
  Widget build(BuildContext context) {
    if (values.length < 2) {
      return SizedBox(
        height: 60,
        child: Center(
          child: Text(
            'O gráfico aparece a partir da segunda compra.',
            style: TextStyle(color: Colors.blueGrey.shade500),
          ),
        ),
      );
    }

    final minV = values.reduce(math.min);
    final maxV = values.reduce(math.max);
    final span = maxV - minV;
    final pad = span == 0 ? (maxV == 0 ? 1.0 : maxV * 0.1) : span * 0.2;
    final minY = math.max(0.0, minV - pad);
    final maxY = maxV + pad;
    final step = values.length > 6 ? (values.length / 5).ceilToDouble() : 1.0;

    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: (values.length - 1).toDouble(),
          minY: minY,
          maxY: maxY,
          gridData: FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 46,
                getTitlesWidget: (value, meta) => Text(compactMoney(value), style: _axisStyle),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                interval: step,
                getTitlesWidget: (value, meta) {
                  final i = value.round();
                  if (i < 0 || i >= labels.length || (value - i).abs() > 0.001) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(labels[i], style: _axisStyle),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i])],
              isCurved: false,
              color: blue,
              barWidth: 3,
              dotData: FlDotData(show: true),
              belowBarData: BarAreaData(show: true, color: blue.withValues(alpha: 0.10)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Barras com rótulo no eixo X. Aceita valores negativos (ex.: "% abaixo da média").
class LabeledBars extends StatelessWidget {
  final List<String> labels;
  final List<double?> values;
  final Color Function(double value) colorFor;
  final String Function(double value) axisLabel;
  final double height;

  const LabeledBars({
    super.key,
    required this.labels,
    required this.values,
    required this.colorFor,
    required this.axisLabel,
    this.height = 190,
  });

  @override
  Widget build(BuildContext context) {
    final present = values.whereType<double>().toList();
    var maxAbs = present.fold<double>(0, (a, b) => math.max(a, b.abs()));
    if (maxAbs == 0) maxAbs = 1;
    final hasNegative = present.any((v) => v < 0);
    final top = maxAbs * 1.2;

    return SizedBox(
      height: height,
      child: BarChart(
        BarChartData(
          alignment: BarChartAlignment.spaceAround,
          maxY: top,
          minY: hasNegative ? -top : 0,
          gridData: FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 46,
                getTitlesWidget: (value, meta) => Text(axisLabel(value), style: _axisStyle),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 26,
                getTitlesWidget: (value, meta) {
                  final i = value.round();
                  if (i < 0 || i >= labels.length) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(labels[i], style: _axisStyle),
                  );
                },
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < values.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: values[i] ?? 0,
                    width: 12,
                    color: values[i] == null ? Colors.blueGrey.shade100 : colorFor(values[i]!),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
