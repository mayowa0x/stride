import 'dart:io';

import 'package:flutter/material.dart';
import 'package:health/health.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/health_sync_service.dart';

class HealthScreen extends StatefulWidget {
  const HealthScreen({super.key});

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  static const _enabledKey = 'stride.health_sync_enabled';

  final _health = Health();
  bool _enabled = false;
  bool _busy = false;
  String _message = 'Health sync is off';
  String _availability = 'Checking availability';
  int _todaySteps = 0;
  double _todayDistance = 0;
  double _todayCalories = 0;
  List<String> _syncHistory = [];

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_enabledKey) ?? false;
    _syncHistory = prefs.getStringList('stride.health_sync_history') ?? [];
    final status = await HealthSyncService.androidAvailability();
    setState(() {
      _enabled = enabled;
      _message = enabled ? 'Health sync is ready' : 'Health sync is off';
      _availability = Platform.isAndroid
          ? status == HealthConnectSdkStatus.sdkAvailable
                ? 'Health Connect available'
                : status ==
                      HealthConnectSdkStatus
                          .sdkUnavailableProviderUpdateRequired
                ? 'Health Connect update required'
                : 'Health Connect unavailable'
          : 'Apple Health available';
    });
    await _refreshToday();
  }

  Future<void> _recordSync(String text) async {
    final prefs = await SharedPreferences.getInstance();
    _syncHistory.insert(0, '${DateTime.now().toIso8601String()} · $text');
    if (_syncHistory.length > 10) _syncHistory.removeLast();
    await prefs.setStringList('stride.health_sync_history', _syncHistory);
  }

  Future<void> _refreshToday() async {
    final summary = await HealthSyncService.readTodaySummary();
    if (!mounted) return;
    setState(() {
      _todaySteps = summary['steps']?.round() ?? 0;
      _todayDistance = summary['distance'] ?? 0;
      _todayCalories = summary['calories'] ?? 0;
    });
  }

  Future<void> _toggleSync() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = 'Requesting health access';
    });
    try {
      await _health.configure();
      if (Platform.isAndroid) {
        final status = await _health.getHealthConnectSdkStatus();
        if (status ==
                HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired ||
            status == HealthConnectSdkStatus.sdkUnavailable) {
          if (status ==
              HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired) {
            await _health.installHealthConnect();
            setState(() {
              _enabled = false;
              _availability = 'Install or update Health Connect';
              _message = 'Opening Health Connect installation';
            });
            await _recordSync('Install/update action requested');
            return;
          }
          setState(() {
            _enabled = false;
            _availability = 'Health Connect unavailable';
            _message = 'Install or enable Health Connect, then try again';
          });
          return;
        }
      }

      const types = [
        HealthDataType.STEPS,
        HealthDataType.DISTANCE_DELTA,
        HealthDataType.ACTIVE_ENERGY_BURNED,
      ];
      const permissions = [HealthDataAccess.READ_WRITE];
      var granted = await _health.requestAuthorization(
        types,
        permissions: permissions,
      );
      if (Platform.isAndroid && granted) {
        granted =
            await _health.hasPermissions(types, permissions: permissions) ??
            false;
      }

      if (!granted) {
        setState(() {
          _enabled = false;
          _message = 'Health access was not granted';
        });
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_enabledKey, true);
      setState(() {
        _enabled = true;
        _message = Platform.isAndroid
            ? 'Connected to Health Connect'
            : 'Connected to Apple Health';
      });
      await _recordSync('Authorization granted · read/write permissions');
      await _refreshToday();
    } catch (error) {
      setState(() {
        _enabled = false;
        _message = 'Health services are unavailable on this device';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, false);
    setState(() {
      _enabled = false;
      _message = 'Health sync is off';
    });
  }

  Future<void> _exportToday() async {
    if (!_enabled) {
      setState(() => _message = 'Enable health sync first');
      return;
    }
    setState(() {
      _busy = true;
      _message = 'Exporting today’s steps';
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final steps = prefs.getInt('stride.history.$today') ?? 0;
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day);
      final saved = await _health.writeHealthData(
        value: steps.toDouble(),
        type: HealthDataType.STEPS,
        startTime: start,
        endTime: now,
      );
      setState(() {
        _message = saved
            ? '$steps steps exported to ${Platform.isAndroid ? 'Health Connect' : 'Apple Health'}'
            : 'Steps could not be exported';
      });
      await _recordSync(saved ? 'Exported $steps steps' : 'Export failed');
      await _refreshToday();
    } catch (_) {
      setState(() => _message = 'Export failed. Check health permissions.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text(
          'Health sync',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(
                colors: [Color(0xFF1B2A42), Color(0xFF151B2E)],
              ),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: [
                Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFFF7A90).withValues(alpha: 0.12),
                  ),
                  child: const Icon(
                    Icons.favorite_rounded,
                    size: 44,
                    color: Color(0xFFFF7A90),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  Platform.isAndroid ? 'Health Connect' : 'Apple Health',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _message,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.58)),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: _busy
                        ? null
                        : (_enabled ? _disconnect : _toggleSync),
                    style: FilledButton.styleFrom(
                      backgroundColor: _enabled
                          ? Colors.white10
                          : const Color(0xFF6EE7A8),
                      foregroundColor: _enabled
                          ? Colors.white
                          : const Color(0xFF0B1020),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_enabled ? 'Disconnect' : 'Connect health'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF151B2E),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Today',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Text(
                  _availability,
                  style: const TextStyle(color: Colors.white54),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _HealthMetric(
                        label: 'Steps',
                        value: NumberFormat.decimalPattern().format(
                          _todaySteps,
                        ),
                      ),
                    ),
                    Expanded(
                      child: _HealthMetric(
                        label: 'Distance',
                        value:
                            '${(_todayDistance / 1000).toStringAsFixed(2)} km',
                      ),
                    ),
                    Expanded(
                      child: _HealthMetric(
                        label: 'Calories',
                        value: _todayCalories.toStringAsFixed(0),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _exportToday,
                    icon: const Icon(Icons.upload_rounded),
                    label: const Text('Export today’s steps'),
                  ),
                ),
                if (_syncHistory.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Recent sync history',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  for (final entry in _syncHistory.take(5))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        entry,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HealthMetric extends StatelessWidget {
  const _HealthMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
      ],
    );
  }
}
