import 'package:flutter/foundation.dart';
import 'package:health/health.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HealthSyncService {
  static final Health _health = Health();
  static bool _configured = false;

  static Future<void> configure() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
  }

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('stride.health_sync_enabled') ?? false;
  }

  static Future<void> exportTodaySteps(int steps) async {
    if (!await isEnabled()) return;
    try {
      await configure();
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day);
      await _health.writeHealthData(
        value: steps.toDouble(),
        type: HealthDataType.STEPS,
        startTime: start,
        endTime: now,
      );
    } catch (error) {
      debugPrint('Stride health export failed: $error');
    }
  }

  static Future<int> readTodaySteps() async {
    if (!await isEnabled()) return 0;
    try {
      await configure();
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day);
      return await _health.getTotalStepsInInterval(start, now);
    } catch (error) {
      debugPrint('Stride health read failed: $error');
      return 0;
    }
  }
}
