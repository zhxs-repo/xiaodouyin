import 'package:flutter_test/flutter_test.dart';
import 'package:xiaodouyin/data/services/danmaku_xml_parser.dart';

import 'perf_utils.dart';

void main() {
  test('danmaku xml parse benchmark (20000 entries)', () {
    const count = 20000;
    final buf = StringBuffer('<i>');
    for (var i = 0; i < count; i++) {
      buf.write('<d p="${(i * 0.13).toStringAsFixed(3)},1,25,16777215,1700000000,0,abcd,$i">测试弹幕文本第 $i 条</d>');
    }
    buf.write('</i>');
    final xml = buf.toString();

    final samples = <int>[];
    var parsedCount = 0;
    for (var run = 0; run < 3; run++) {
      final sw = Stopwatch()..start();
      final result = DanmakuXmlParser.parse(xml);
      sw.stop();
      samples.add(sw.elapsedMicroseconds);
      parsedCount = result.length;
    }
    final summary = summarizeMicros(samples);
    logPerf('danmaku_xml_parse', {
      'entries': parsedCount,
      'xml_chars': xml.length,
      ...summary.toJson(),
    });
    expect(parsedCount, count);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
