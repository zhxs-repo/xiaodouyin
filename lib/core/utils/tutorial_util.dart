import 'package:flutter/material.dart';

/// 操作教程对话框
void showTutorialDialog(BuildContext context) {
  showDialog(
    context: context,
    builder: (ctx) {
      final colorScheme = Theme.of(ctx).colorScheme;
      return Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 标题栏
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
              ),
              child: Row(
                children: [
                  Icon(Icons.help_outline, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text('操作教程', style: TextStyle(color: colorScheme.onSurface, fontSize: 16, fontWeight: FontWeight.bold))),
                  IconButton(icon: Icon(Icons.close, color: colorScheme.onSurfaceVariant, size: 18), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
            ),
            // 内容
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _section('核心操作'),
                    _item('上下滑动', '切换上一个/下一个视频'),
                    _item('单击屏幕', '暂停/继续播放（UI隐藏时恢复显示）'),
                    _item('双击屏幕', '点赞（红心飘浮动画）'),
                    _item('右滑屏幕', '截取当前帧并保存到相册'),
                    _section('右侧操作栏'),
                    _item('收藏红心', '收藏/取消收藏当前视频'),
                    _item('截图', '截取当前帧并保存到系统相册'),
                    _item('倍速', '选择播放倍速(0.25x~5.0x)'),
                    _item('旋转', '三态切换：竖屏→横屏1.8x→横屏2.24x'),
                    _item('弹幕', '开启/关闭弹幕显示'),
                    _item('更多', '下一个/删除/跳转/定时器/笔记本/手势模式'),
                    _section('底部信息栏'),
                    _item('视频信息', '显示当前视频名（可调透明度）'),
                    _item('进度条', '显示播放进度，可拖拽跳转'),
                    _section('顶部栏'),
                    _item('列表按钮', '打开视频列表（搜索/筛选/去重）'),
                    _item('设置按钮', '打开设置面板'),
                    _section('视频列表'),
                    _item('搜索框', '按文件名/博主名搜索'),
                    _item('列数切换', '2~6列网格展示'),
                    _item('重复检测', '查找同名重复视频'),
                    _item('博主筛选', '按博主分组'),
                    _item('长按视频项', '删除视频（需确认）'),
                    _section('文件夹'),
                    _item('首页入口', '递归列出含视频的文件夹，无需密码'),
                    _item('扫描范围', '最深 3 层，跳过隐藏目录和 .nomedia 目录'),
                    _item('点击视频', '以长视频模式从该集连播整个文件夹'),
                    _section('长视频弹幕'),
                    _item('同名 .xml', '切集时自动加载同目录同名的 B 站弹幕文件'),
                    _item('弹幕按钮', '开关弹幕、调整样式、手动选择弹幕文件'),
                    _section('密码设置'),
                    _item('模式入口', '短视频/长视频/图库/在线无需密码直接进入'),
                    _item('修改密码', '全局设置-密码设置，先验证当前密码'),
                    _section('文件命名规则'),
                    _item('格式', '博主名_抖音ID_日期_序号.mp4'),
                    _item('示例', '小美_abc123_20240101_1.mp4'),
                    _section('存储路径'),
                    _item('视频目录', '可在设置中自定义'),
                    _item('图片目录', '可在设置中自定义'),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

Widget _section(String title) => Builder(builder: (context) {
  final colorScheme = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: Text(title, style: TextStyle(color: colorScheme.tertiary, fontSize: 13, fontWeight: FontWeight.bold)),
  );
});

Widget _item(String label, String desc) => Builder(builder: (context) {
  final colorScheme = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.only(left: 8, bottom: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text(label, style: TextStyle(color: colorScheme.onSurface, fontSize: 12, fontWeight: FontWeight.w500)),
        ),
        Expanded(
          child: Text(desc, style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12)),
        ),
      ],
    ),
  );
});
