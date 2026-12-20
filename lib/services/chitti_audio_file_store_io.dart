import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'chitti_audio_file_store.dart';

class ChittiAudioFileStoreImpl implements ChittiAudioFileStore {
  late Directory _directory;

  @override
  Future<void> init(String projectId) async {
    final root = await getApplicationDocumentsDirectory();
    _directory = Directory('${root.path}/chitti_voice_cache/$projectId');
    if (!_directory.existsSync()) _directory.createSync(recursive: true);
  }

  File _file(String key) => File('${_directory.path}/$key.mp3');

  @override
  Future<bool> exists(String key) async => _file(key).existsSync();

  @override
  Future<List<int>?> read(String key) async {
    final file = _file(key);
    return file.existsSync() ? file.readAsBytes() : null;
  }

  @override
  Future<void> write(String key, List<int> bytes) async =>
      _file(key).writeAsBytes(bytes, flush: true);

  @override
  Future<void> delete(String key) async {
    final file = _file(key);
    if (file.existsSync()) file.deleteSync();
  }

  @override
  Future<void> clear() async {
    for (final file in _directory.listSync().whereType<File>()) {
      if (file.path.toLowerCase().endsWith('.mp3')) file.deleteSync();
    }
  }
}
