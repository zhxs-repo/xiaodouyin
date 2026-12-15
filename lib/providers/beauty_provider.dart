import 'package:flutter/material.dart';
import '../data/services/file_service.dart';

class BeautyProvider extends ChangeNotifier {
  final FileService _fileService;
  List<String> _images = [];
  int _currentPreviewIndex = 0;
  String? _currentFolder;
  double _rotation = 0;

  BeautyProvider(this._fileService);

  List<String> get images => _images;
  int get currentPreviewIndex => _currentPreviewIndex;
  String? get currentFolder => _currentFolder;
  double get rotation => _rotation;

  Future<void> loadImages() async {
    final images = await _fileService.scanImageFiles();
    // 避免相同列表重复触发notifyListeners
    if (_images.length == images.length &&
        (_images.isEmpty || _images.every((e) => images.contains(e)))) {
      return;
    }
    _images = images;
    notifyListeners();
  }

  void setPreviewIndex(int index) {
    _currentPreviewIndex = index;
    notifyListeners();
  }

  void nextImage() {
    if (_currentPreviewIndex < _images.length - 1) {
      _currentPreviewIndex++;
      notifyListeners();
    }
  }

  void prevImage() {
    if (_currentPreviewIndex > 0) {
      _currentPreviewIndex--;
      notifyListeners();
    }
  }

  void rotate90() {
    _rotation = (_rotation + 90) % 360;
    notifyListeners();
  }
}
