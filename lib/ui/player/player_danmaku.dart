import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../core/utils/toast_util.dart';
import '../../data/services/danmaku_xml_parser.dart';
import '../../providers/danmaku_provider.dart';
import '../widgets/danmaku_settings_sheet.dart';

/// 统一的弹幕设置底部弹窗入口。
void showDanmakuSettingsSheet(
  BuildContext context, {
  Future<void> Function()? onPickFile,
}) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    isScrollControlled: true,
    builder: (_) => DanmakuSettingsSheet(onPickFile: onPickFile),
  );
}

/// 手动选择并加载 XML 弹幕文件，成功后写入 [danmaku] 并提示。
Future<void> pickAndLoadDanmakuFile(
  BuildContext context,
  DanmakuProvider danmaku, {
  VoidCallback? onBeforeLoad,
}) async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['xml'],
    dialogTitle: '选择弹幕文件',
  );
  final path =
      result == null || result.files.isEmpty ? null : result.files.first.path;
  if (path == null) return;

  final danmakus = await DanmakuXmlParser.loadFile(path);
  if (!context.mounted) return;
  if (danmakus.isEmpty) {
    ToastUtil.show(context, '该文件未解析到弹幕');
    return;
  }
  onBeforeLoad?.call();
  danmaku.loadTimeline(danmakus, sourcePath: path);
  ToastUtil.show(context, '已加载 ${danmakus.length} 条弹幕');
}
