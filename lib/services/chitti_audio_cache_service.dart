import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'chitti/chitti_speech_text_service.dart';
import 'chitti_audio_file_store.dart';
import 'chitti_audio_file_store_io.dart'
    if (dart.library.html) 'chitti_audio_file_store_web.dart';

typedef ChittiNeuralAudioFetcher = Future<List<int>?> Function(String text);

/// Local-first audio dispatcher. Online TTS is optional and injected by the
/// host; no provider or secret is required for the app to work offline.
class ChittiAudioCacheService {
  ChittiAudioCacheService._();
  static final ChittiAudioCacheService instance = ChittiAudioCacheService._();

  static const int maxBytes = 50 * 1024 * 1024;
  static const int targetBytes = 40 * 1024 * 1024;
  static const String _boxName = 'chitti_audio_metadata_v1';

  final AudioPlayer _player = AudioPlayer();
  final FlutterTts _fallback = FlutterTts();
  final ChittiAudioFileStore _files = ChittiAudioFileStoreImpl();
  Box<dynamic>? _metadata;
  String? _projectId;

  /// Optional provider supplied by the host. Null keeps the app fully local;
  /// when configured, returned bytes are written to the project cache.
  ChittiNeuralAudioFetcher? onlineFetcher;

  Future<void> init({String projectId = 'allin1'}) async {
    if (!Hive.isBoxOpen(_boxName)) await Hive.initFlutter();
    _metadata ??= await Hive.openBox<dynamic>(_boxName);
    if (_projectId != projectId) {
      _projectId = projectId;
      await _files.init(projectId);
    }
    await _prune();
  }

  Future<void> speak(
    String text, {
    String projectId = 'allin1',
    Map<String, String> bundledAssets = const <String, String>{},
    ChittiNeuralAudioFetcher? fetchOnline,
    String locale = 'ta-IN',
  }) async {
    await init(projectId: projectId);
    final cleaned = ChittiSpeechTextService.prepare(text);
    if (cleaned.isEmpty) return;
    final asset = bundledAssets[cleaned];
    if (asset != null) {
      await _player.play(AssetSource(asset));
      return;
    }
    final key = _key(cleaned, locale);
    final cached = await _files.read(key);
    if (cached != null && cached.isNotEmpty) {
      await _touch(key, cached.length);
      await _player.play(BytesSource(Uint8List.fromList(cached)));
      return;
    }
    if (fetchOnline != null) {
      try {
        final bytes = await fetchOnline(cleaned);
        if (bytes != null && bytes.isNotEmpty) {
          await _files.write(key, bytes);
          await _touch(key, bytes.length);
          await _prune();
          await _player.play(BytesSource(Uint8List.fromList(bytes)));
          return;
        }
      } catch (_) {
        // Offline/quota/provider errors intentionally fall through.
      }
    }
    await _fallback.setLanguage(locale);
    await _fallback.speak(cleaned);
  }

  /// Plays only an already-cached response. Hosts that need their own TTS
  /// lifecycle (for example hands-free listening) can fall back to their
  /// existing configured engine when this returns false.
  Future<bool> playCached(
    String text, {
    String projectId = 'allin1',
    Map<String, String> bundledAssets = const <String, String>{},
    String locale = 'ta-IN',
  }) async {
    await init(projectId: projectId);
    final cleaned = ChittiSpeechTextService.prepare(text);
    if (cleaned.isEmpty) return false;
    final asset = bundledAssets[cleaned];
    if (asset != null) {
      await _player.play(AssetSource(asset));
      return true;
    }
    final key = _key(cleaned, locale);
    final bytes = await _files.read(key);
    if (bytes == null || bytes.isEmpty) return false;
    await _touch(key, bytes.length);
    await _player.play(BytesSource(Uint8List.fromList(bytes)));
    return true;
  }

  Future<void> clear() async {
    await init();
    await _files.clear();
    for (final key in _metadata!.keys.toList()) {
      final raw = _metadata!.get(key);
      if (raw is Map && raw['projectId'] == _projectId) {
        await _metadata!.delete(key);
      }
    }
  }

  String _key(String text, String locale) => sha256
      .convert('$locale:$text'.toLowerCase().codeUnits)
      .toString();

  Future<void> _touch(String key, int bytes) async {
    final metadataKey = '${_projectId ?? 'allin1'}:$key';
    await _metadata!.put(metadataKey, <String, dynamic>{
      'hash': key,
      'projectId': _projectId ?? 'allin1',
      'byteSize': bytes,
      'lastAccessedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> _prune() async {
    final items = <Map<String, dynamic>>[];
    var total = 0;
    for (final raw in _metadata!.values) {
      if (raw is! Map || raw['projectId'] != (_projectId ?? 'allin1')) {
        continue;
      }
      final item = Map<String, dynamic>.from(raw);
      total += item['byteSize'] as int? ?? 0;
      items.add(item);
    }
    items.sort(
      (a, b) => (a['lastAccessedAt'] as int? ?? 0)
          .compareTo(b['lastAccessedAt'] as int? ?? 0),
    );
    for (final item in items) {
      if (total <= targetBytes) break;
      final key = item['hash'] as String?;
      if (key == null) continue;
      await _files.delete(key);
      total -= item['byteSize'] as int? ?? 0;
      await _metadata!.delete('${_projectId ?? 'allin1'}:$key');
    }
  }
}
