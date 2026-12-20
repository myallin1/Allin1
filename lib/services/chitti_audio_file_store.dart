abstract class ChittiAudioFileStore {
  Future<void> init(String projectId);
  Future<bool> exists(String key);
  Future<List<int>?> read(String key);
  Future<void> write(String key, List<int> bytes);
  Future<void> delete(String key);
  Future<void> clear();
}
