import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/online_provider.dart';
import '../../core/constants/app_constants.dart';
import '../../data/models/online_category.dart';
import 'online_image_swipe_page.dart';
import 'online_video_swipe_page.dart';
import '../widgets/glass_entry_card.dart';

class OnlinePage extends StatefulWidget {
  const OnlinePage({super.key});

  @override
  State<OnlinePage> createState() => _OnlinePageState();
}

class _OnlinePageState extends State<OnlinePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<OnlineProvider>().loadCategories();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('在线模式')),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        children: [
          GlassEntryCard(
            icon: Icons.play_circle_outline,
            title: '在线短视频',
            subtitle: '随机短视频 · 播放页内可切换 16 个分类',
            color: colorScheme.primary,
            onTap: _openVideoFeed,
          ),
          const SizedBox(height: 14),
          GlassEntryCard(
            icon: Icons.photo_library_outlined,
            title: '在线图片',
            subtitle: '随机壁纸 · 播放页内可切换 5 个分类',
            color: colorScheme.tertiary,
            onTap: _openImageFeed,
          ),
          const SizedBox(height: 14),
          GlassEntryCard(
            icon: Icons.cast_connected,
            title: '网络串流',
            subtitle: '输入 http(s)/rtmp/rtsp 链接或本地路径播放',
            color: colorScheme.secondary,
            onTap: _showStreamingDialog,
          ),
        ],
      ),
    );
  }

  void _openVideoFeed() {
    final provider = context.read<OnlineProvider>();
    final category =
        _categoryOf(provider.videoCategories, AppConstants.defaultVideoCategoryId);
    provider.initVideoSwipeList(category.id, categoryName: category.name);
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => const OnlineVideoSwipePage()));
  }

  void _openImageFeed() {
    final provider = context.read<OnlineProvider>();
    final category =
        _categoryOf(provider.imageCategories, AppConstants.defaultImageCategoryId);
    provider.initImageSwipeList(category.id, categoryName: category.name);
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => const OnlineImageSwipePage()));
  }

  OnlineCategory _categoryOf(List<OnlineCategory> categories, String id) =>
      categories.firstWhere((c) => c.id == id, orElse: () => categories.first);

  void _showStreamingDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => _StreamingDialog(
        onSubmit: (url, title) {
          Navigator.of(ctx).pop();
          _startStreaming(url, title);
        },
      ),
    );
  }

  void _startStreaming(String url, String? title) {
    context.read<OnlineProvider>().setStreamingUrl(url, title: title);
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => const OnlineVideoSwipePage()));
  }
}

class _StreamingDialog extends StatefulWidget {
  final void Function(String url, String? title) onSubmit;
  const _StreamingDialog({required this.onSubmit});

  @override
  State<_StreamingDialog> createState() => _StreamingDialogState();
}

class _StreamingDialogState extends State<_StreamingDialog> {
  final _urlController = TextEditingController();
  final _titleController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _urlController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() != true) return;
    final url = _urlController.text.trim();
    final rawTitle = _titleController.text.trim();
    widget.onSubmit(url, rawTitle.isEmpty ? null : rawTitle);
  }

  String? _validateUrl(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return '请输入播放链接';
    final isHttp = v.startsWith('http://') || v.startsWith('https://');
    final isRtmp = v.startsWith('rtmp://') || v.startsWith('rtsp://');
    final isFile = v.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(v) ||
        v.startsWith('file://');
    if (!isHttp && !isRtmp && !isFile) {
      return '仅支持 http(s)/rtmp/rtsp 链接或本地文件路径';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.cast_connected, color: colorScheme.primary),
          const SizedBox(width: 8),
          const Text('串流播放'),
        ],
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _urlController,
              autofocus: true,
              keyboardType: TextInputType.url,
              maxLines: 3,
              minLines: 1,
              inputFormatters: [
                LengthLimitingTextInputFormatter(2048),
              ],
              decoration: const InputDecoration(
                labelText: '播放链接',
                hintText: 'http(s)://... 或本地文件路径',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.link),
              ),
              validator: _validateUrl,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _titleController,
              maxLength: 30,
              inputFormatters: [
                LengthLimitingTextInputFormatter(30),
              ],
              decoration: const InputDecoration(
                labelText: '标题（可选）',
                hintText: '串流播放',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.title),
                counterText: '',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.play_arrow),
          label: const Text('开始播放'),
          onPressed: _submit,
        ),
      ],
    );
  }
}
