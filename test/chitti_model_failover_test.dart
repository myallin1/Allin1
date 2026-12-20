import 'package:erode_superapp/services/chitti/chitti_model_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    for (final m in kChittiModels) {
      clearChittiModelCooldown(m.id);
    }
  });

  test('resolveChittiModelCandidates skips cooling-down preferred model', () {
    final now = DateTime(2026, 12, 20, 12);
    final preferred = kChittiModels.first.id;
    final backup = kChittiModels[1].id;

    markChittiModelCooldown(preferred);

    final candidates = resolveChittiModelCandidates(
      preferredId: preferred,
      keyFor: (m) => 'key-${m.id}',
      now: now,
    );

    expect(candidates.first.id, backup);
    expect(candidates.any((m) => m.id == preferred), isFalse);
  });

  test('resolveChittiModelCandidates falls back to ordered list when all cool down', () {
    final now = DateTime(2026, 12, 20, 12);
    for (final m in kChittiModels) {
      markChittiModelCooldown(m.id);
    }

    final candidates = resolveChittiModelCandidates(
      preferredId: kChittiModels.first.id,
      keyFor: (m) => 'key-${m.id}',
      now: now,
    );

    expect(candidates.length, kChittiModels.length);
    expect(candidates.first.id, kChittiModels.first.id);
  });

  test('cooldown expires cleanly after duration', () {
    final model = kChittiModels.first.id;
    markChittiModelCooldown(model, duration: const Duration(seconds: 1));
    expect(isChittiModelCoolingDown(model, now: DateTime.now()), isTrue);
    expect(
      isChittiModelCoolingDown(
        model,
        now: DateTime.now().add(const Duration(seconds: 5)),
      ),
      isFalse,
    );
  });
}
