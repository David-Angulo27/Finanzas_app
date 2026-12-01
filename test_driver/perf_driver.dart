// Guarda en build/perf/ lo que mide integration_test/perf_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  responseDataCallback: (data) async {
    if (data == null) return;
    final out = Directory('build/perf')..createSync(recursive: true);
    for (final MapEntry(:key, :value) in data.entries) {
      if (value is Map<String, dynamic> && value.containsKey('traceEvents')) {
        final summary = TimelineSummary.summarize(Timeline.fromJson(value));
        await summary.writeTimelineToFile(
          key,
          destinationDirectory: out.path,
          includeSummary: true,
        );
      }
    }
    File('${out.path}/tiempos.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(data['tiempos']),
    );
  },
);
