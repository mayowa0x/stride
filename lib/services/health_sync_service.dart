import 'package:flutter/foundation.dart';
import 'package:health/health.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HealthSyncService {
  static final Health _health = Health();
  static bool _configured = false;
  static const readTypes = <HealthDataType>[
    HealthDataType.STEPS,
    HealthDataType.DISTANCE_DELTA,
    HealthDataType.ACTIVE_ENERGY_BURNED,
  ];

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

  static Future<Map<String, double>> readTodaySummary() async {
    if (!await isEnabled()) return {'steps': 0, 'distance': 0, 'calories': 0};
    try {
      await configure();
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day);
      final steps = await _health.getTotalStepsInInterval(start, now);
      final points = await _health.getHealthDataFromTypes(
        types: const [
          HealthDataType.DISTANCE_DELTA,
          HealthDataType.ACTIVE_ENERGY_BURNED,
        ],
        startTime: start,
        endTime: now,
      );
      var distance = 0.0;
      var calories = 0.0;
      for (final point in points) {
        if (point.value is NumericHealthValue) {
          final value = (point.value as NumericHealthValue).numericValue;
          if (point.type == HealthDataType.DISTANCE_DELTA) {
            distance += value.toDouble();
          } else if (point.type == HealthDataType.ACTIVE_ENERGY_BURNED) {
            calories += value.toDouble();
          }
        }
      }
      return {
        'steps': steps.toDouble(),
        'distance': distance,
        'calories': calories,
      };
    } catch (error) {
      debugPrint('Stride health summary read failed: $error');
      return {'steps': 0, 'distance': 0, 'calories': 0};
    }
  }

  static Future<HealthConnectSdkStatus?> androidAvailability() async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    await configure();
    return _health.getHealthConnectSdkStatus();
  }
}
