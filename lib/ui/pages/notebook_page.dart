import 'dart:convert';
import 'package:flutter/material.dart';
import '../../data/services/storage_service.dart';
import '../../core/constants/storage_keys.dart';

class _Note {
  final String id;
  String content;
  _Note(this.id, this.content);

  Map<String, dynamic> toJson() => {'id': id, 'content': content};
  factory _Note.fromJson(Map<String, dynamic> json) =>
      _Note(json['id'] as String, json['content'] as String);
}

class NotebookPage extends StatefulWidget {
  const NotebookPage({super.key});

  @override
  State<NotebookPage> createState() => _NotebookPageState();
}

class _NotebookPageState extends State<NotebookPage> {
  List<_Note> _notes = [];
  bool _isLoading = true;
  int _nextId = 0;

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  Future<void> _loadNotes() async {
    final storage = await StorageService.getInstance();
    final saved = storage.getStringList(StorageKeys.videoNotebook);
    if (mounted) {
      setState(() {
        if (saved != null) {
          _notes = saved.map((s) {
            try {
              return _Note.fromJson(jsonDecode(s) as Map<String, dynamic>);
            } catch (_) {
              // 兼容旧格式：纯文本字符串
              return _Note('${_nextId++}', s);
            }
          }).toList();
        }
        _isLoading = false;
      });
    }
  }

  Future<void> _saveNotes() async {
    final storage = await StorageService.getInstance();
    final data = _notes.map((n) => jsonEncode(n.toJson())).toList();
    await storage.setStringList(StorageKeys.videoNotebook, data);
  }

  void _showNoteDialog({int? index}) {
    final existing = index == null ? null : _notes[index];
    final controller =
        TextEditingController(text: existing?.content ?? '');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '添加笔记' : '编辑笔记'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: existing == null
              ? const InputDecoration(hintText: '输入笔记内容...')
              : null,
          onSubmitted: existing == null ? (_) => Navigator.pop(ctx) : null,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isNotEmpty) {
                Navigator.pop(ctx);
                setState(() {
                  if (existing == null) {
                    _notes.add(_Note('${_nextId++}', text));
                  } else {
                    existing.content = text;
                  }
                });
                _saveNotes();
              }
            },
            child: Text(existing == null ? '添加' : '保存'),
          ),
        ],
      ),
    ).then((_) => controller.dispose());
  }

  void _deleteNote(int index) {
    setState(() => _notes.removeAt(index));
    _saveNotes();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('笔记本')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _notes.isEmpty
              ? Center(child: Text('暂无笔记', style: TextStyle(color: colorScheme.onSurfaceVariant)))
              : ListView.builder(
                  itemCount: _notes.length,
                  itemBuilder: (context, index) => Dismissible(
                    key: ValueKey(_notes[index].id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 16),
                      color: colorScheme.error.withValues(alpha: 0.3),
                      child: Icon(Icons.delete, color: colorScheme.onError),
                    ),
                    onDismissed: (_) => _deleteNote(index),
                    child: ListTile(
                      title: Text(_notes[index].content, style: TextStyle(color: colorScheme.onSurface, fontSize: 13)),
                      leading: Text('${index + 1}', style: TextStyle(color: colorScheme.onSurfaceVariant)),
                      onTap: () => _showNoteDialog(index: index),
                    ),
                  ),
                ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showNoteDialog(),
        child: const Icon(Icons.add),
      ),
    );
  }
}
