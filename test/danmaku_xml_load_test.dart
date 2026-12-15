import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:xiaodouyin/data/services/danmaku_xml_parser.dart';

void main() {
  test('loadFile 大文件通过后台 isolate 解析', () async {
    final dir = Directory.systemTemp.createTempSync('xiaodouyin_danmaku_load_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    const count = 3000;
    final buf = StringBuffer('<i>');
    for (var i = 0; i < count; i++) {
      buf.write('<d p="${(i * 0.1).toStringAsFixed(3)},1,25,16777215,1700000000,0,abcd,$i">弹幕内容第 $i 条</d>');
    }
    buf.write('</i>');
    final file = File(p.join(dir.path, 'danmaku.xml'));
    file.writeAsStringSync(buf.toString());

    final result = await DanmakuXmlParser.loadFile(file.path);
    expect(result.length, count);
    expect(result.first.timeSec, closeTo(0, 0.001));
    expect(result.last.timeSec, closeTo((count - 1) * 0.1, 0.001));
  });
}
