import 'chitti_audio_file_store.dart';

/// Web has no dart:io filesystem. Audio remains functional through the
/// provider's returned bytes, but persistent disk caching is disabled.
class ChittiAudioFileStoreImpl implements ChittiAudioFileStore {
  @override
  Future<void> init(String projectId) async {}

  @override
  Future<bool> exists(String key) async => false;

  @override
  Future<List<int>?> read(String key) async => null;

  @override
  Future<void> write(String key, List<int> bytes) async {}

  @override
  Future<void> delete(String key) async {}

  @override
  Future<void> clear() async {}
}
