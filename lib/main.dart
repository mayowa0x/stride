import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const StrideApp());
}

class StrideApp extends StatelessWidget {
  const StrideApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Stride',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B1020),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF6EE7A8),
          secondary: Color(0xFF8EA7FF),
          surface: Color(0xFF151B2E),
        ),
      ),
      home: const StrideHomePage(),
    );
  }
}

class StrideHomePage extends StatefulWidget {
  const StrideHomePage({super.key});

  @override
  State<StrideHomePage> createState() => _StrideHomePageState();
}

class _StrideHomePageState extends State<StrideHomePage> {
  static const _goalKey = 'stride.daily_goal';
  static const _historyPrefix = 'stride.history.';

  late SharedPreferences _prefs;
  StreamSubscription<StepCount>? _stepSubscription;
  StreamSubscription<PedestrianStatus>? _statusSubscription;

  int _steps = 0;
  int _goal = 8000;
  int _baseline = -1;
  String _status = 'Checking motion';
  String _trackingMessage = 'Waiting for motion sensors';
  bool _loading = true;
  String _activeDay = '';

  final Map<String, int> _history = {};

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    _prefs = await SharedPreferences.getInstance();
    _goal = _prefs.getInt(_goalKey) ?? 8000;

    final today = _dayKey(DateTime.now());
    _activeDay = today;
    _steps = _prefs.getInt('$_historyPrefix$today') ?? 0;

    await _loadHistory();
    await _requestPermission();
  }

  Future<void> _loadHistory() async {
    final today = DateTime.now();
    for (var offset = 6; offset >= 0; offset--) {
      final day = today.subtract(Duration(days: offset));
      final key = _dayKey(day);
      _history[key] = _prefs.getInt('$_historyPrefix$key') ?? 0;
    }
  }

  Future<void> _requestPermission() async {
    final activityPermission = await Permission.activityRecognition.request();
    final motionPermission = await Permission.sensors.request();
    final granted = activityPermission.isGranted || motionPermission.isGranted;

    if (!granted) {
      setState(() {
        _loading = false;
        _trackingMessage = 'Motion access is needed to count steps';
      });
      return;
    }

    _startTracking();
  }

  void _startTracking() {
    _stepSubscription = Pedometer.stepCountStream.listen(
      _onStepCount,
      onError: _onStepCountError,
    );
    _statusSubscription = Pedometer.pedestrianStatusStream.listen(
      (event) => setState(() => _status = event.status),
      onError: (_) => setState(() => _status = 'Unknown'),
    );

    setState(() {
      _loading = false;
      _trackingMessage = 'Step tracking is live';
    });
  }

  void _onStepCount(StepCount event) {
    final today = _dayKey(DateTime.now());
    if (_activeDay != today) {
      _activeDay = today;
      _baseline = event.steps;
      _steps = 0;
    }

    if (_baseline < 0) {
      _baseline = event.steps;
    }

    final nextSteps = event.steps >= _baseline
        ? event.steps - _baseline
        : event.steps;
    setState(() {
      _steps = nextSteps;
      _history[today] = nextSteps;
    });
    _prefs.setInt('$_historyPrefix$today', nextSteps);
  }

  void _onStepCountError(Object error) {
    setState(() {
      _trackingMessage =
          'Sensors unavailable. You can still set goals and view history.';
      _status = 'Unavailable';
    });
  }

  String _dayKey(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

  Future<void> _setGoal(int goal) async {
    setState(() => _goal = goal);
    await _prefs.setInt(_goalKey, goal);
  }

  void _showGoalPicker() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF151B2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        const options = [5000, 8000, 10000, 12000, 15000];
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const Text(
                  'Daily goal',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                for (final option in options)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(NumberFormat.compact().format(option)),
                    subtitle: Text('$option steps'),
                    trailing: _goal == option
                        ? const Icon(
                            Icons.check_circle_rounded,
                            color: Color(0xFF6EE7A8),
                          )
                        : null,
                    onTap: () {
                      _setGoal(option);
                      Navigator.pop(context);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _stepSubscription?.cancel();
    _statusSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_steps / _goal).clamp(0.0, 1.0);
    final distanceKm = _steps * 0.000762;
    final calories = (_steps * 0.04).round();

    return Scaffold(
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _initialize,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              DateFormat('EEEE, MMM d').format(DateTime.now()),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.58),
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Good morning',
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: const Color(0xFF151B2E),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(
                            Icons.person_outline_rounded,
                            color: Color(0xFF8EA7FF),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF1B2A42), Color(0xFF151B2E)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Column(
                        children: [
                          SizedBox(
                            width: 190,
                            height: 190,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                SizedBox(
                                  width: 190,
                                  height: 190,
                                  child: CircularProgressIndicator(
                                    value: progress,
                                    strokeWidth: 14,
                                    strokeCap: StrokeCap.round,
                                    backgroundColor: Colors.white10,
                                    valueColor: const AlwaysStoppedAnimation(
                                      Color(0xFF6EE7A8),
                                    ),
                                  ),
                                ),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      NumberFormat.compact().format(_steps),
                                      style: const TextStyle(
                                        fontSize: 46,
                                        height: 1,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      'STEPS',
                                      style: TextStyle(
                                        color: Colors.white54,
                                        letterSpacing: 2,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            '${(_goal - _steps).clamp(0, _goal)} steps to goal',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton(
                            onPressed: _showGoalPicker,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF6EE7A8),
                              side: const BorderSide(color: Color(0xFF315A49)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text('Goal: $_goal'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _MetricCard(
                            icon: Icons.route_rounded,
                            label: 'Distance',
                            value: '${distanceKm.toStringAsFixed(2)} km',
                            color: const Color(0xFF8EA7FF),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _MetricCard(
                            icon: Icons.local_fire_department_rounded,
                            label: 'Calories',
                            value: '$calories kcal',
                            color: const Color(0xFFFFB86B),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'This week',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          _trackingMessage,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.42),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      height: 210,
                      padding: const EdgeInsets.fromLTRB(12, 18, 18, 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF151B2E),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: _WeekChart(history: _history, goal: _goal),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF151B2E),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF6EE7A8,
                              ).withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.directions_walk_rounded,
                              color: Color(0xFF6EE7A8),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Current status',
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  _status,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF151B2E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 10),
          Text(
            label,
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _WeekChart extends StatelessWidget {
  const _WeekChart({required this.history, required this.goal});

  final Map<String, int> history;
  final int goal;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final values = List.generate(7, (index) {
      final day = now.subtract(Duration(days: 6 - index));
      final key = DateFormat('yyyy-MM-dd').format(day);
      return history[key] ?? 0;
    });
    final maxValue = values.fold<int>(
      goal,
      (maximum, value) => value > maximum ? value : maximum,
    );

    return BarChart(
      BarChartData(
        maxY: maxValue * 1.12,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          leftTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index > 6) {
                  return const SizedBox.shrink();
                }
                final day = now.subtract(Duration(days: 6 - index));
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    DateFormat('E').format(day).substring(0, 1),
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: List.generate(7, (index) {
          final isToday = index == 6;
          return BarChartGroupData(
            x: index,
            barRods: [
              BarChartRodData(
                toY: values[index].toDouble(),
                width: 18,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(7),
                ),
                color: isToday
                    ? const Color(0xFF6EE7A8)
                    : const Color(0xFF8EA7FF).withValues(alpha: 0.55),
              ),
            ],
          );
        }),
      ),
    );
  }
}
