import 'dart:io';

import 'package:flutter/material.dart';
import 'package:health/health.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_enabledKey) ?? false;
    setState(() {
      _enabled = enabled;
      _message = enabled ? 'Health sync is ready' : 'Health sync is off';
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
          await _health.installHealthConnect();
          setState(() {
            _enabled = false;
            _message = 'Install or enable Health Connect, then try again';
          });
          return;
        }
      }
      const types = [HealthDataType.STEPS];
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
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _exportToday,
                    icon: const Icon(Icons.upload_rounded),
                    label: const Text('Export today’s steps'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
