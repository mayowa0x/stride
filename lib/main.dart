import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';
import 'screens/auth_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/insights_screen.dart';
import 'screens/routes_screen.dart';
import 'screens/health_screen.dart';
import 'screens/settings_screen.dart';
import 'services/reminder_service.dart';
import 'services/health_sync_service.dart';
import 'theme_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await strideThemeController.load();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    await ReminderService.initialize();
    await ReminderService.syncPushToken();
  } catch (_) {
    // The app remains usable until Firebase platform configuration is added.
  }
  runApp(const StrideApp());
}

class StrideApp extends StatelessWidget {
  const StrideApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: strideThemeController,
      builder: (context, _) {
        final midnight = strideThemeController.label == 'Midnight';
        final ocean = strideThemeController.label == 'Ocean';
        final forest = strideThemeController.label == 'Forest';
        final sunset = strideThemeController.label == 'Sunset';
        final seed = ocean
            ? const Color(0xFF60A5FA)
            : forest
            ? const Color(0xFF86EFAC)
            : sunset
            ? const Color(0xFFFDBA74)
            : const Color(0xFF6EE7A8);
        return MaterialApp(
          title: 'Stride',
          debugShowCheckedModeBanner: false,
          themeMode: strideThemeController.mode,
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.light,
            colorScheme: ColorScheme.fromSeed(
              seedColor: seed,
              brightness: Brightness.light,
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            scaffoldBackgroundColor: midnight
                ? const Color(0xFF080A12)
                : const Color(0xFF0B1020),
            colorScheme:
                ColorScheme.fromSeed(
                  seedColor: seed,
                  brightness: Brightness.dark,
                  surface: midnight
                      ? const Color(0xFF080A12)
                      : const Color(0xFF0B1020),
                ).copyWith(
                  primary: midnight
                      ? const Color(0xFF6EE7A8)
                      : ocean
                      ? const Color(0xFF60A5FA)
                      : forest
                      ? const Color(0xFF86EFAC)
                      : sunset
                      ? const Color(0xFFFDBA74)
                      : const Color(0xFF6EE7A8),
                ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: const Color(0xFF151B2E),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          routes: {
            '/home': (_) => const StrideHomePage(),
            '/auth': (_) => const AuthScreen(),
          },
          home: const StrideStart(),
        );
      },
    );
  }
}

class StrideStart extends StatefulWidget {
  const StrideStart({super.key});

  @override
  State<StrideStart> createState() => _StrideStartState();
}

class _StrideStartState extends State<StrideStart> {
  bool _loading = true;
  Widget _next = const StrideHomePage();

  @override
  void initState() {
    super.initState();
    _resolveStart();
  }

  Future<void> _resolveStart() async {
    final prefs = await SharedPreferences.getInstance();
    final onboardingComplete =
        prefs.getBool('stride.onboarding_complete') ?? false;
    final firebaseReady = Firebase.apps.isNotEmpty;
    final signedIn =
        Firebase.apps.isNotEmpty && FirebaseAuth.instance.currentUser != null;

    setState(() {
      if (!onboardingComplete) {
        _next = const OnboardingScreen();
      } else if (!signedIn && firebaseReady) {
        _next = const AuthScreen();
      } else {
        _next = const StrideHomePage();
      }
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFF6EE7A8)),
        ),
      );
    }
    return _next;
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
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _goalSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _historySubscription;
  StreamSubscription<StepCount>? _stepSubscription;
  StreamSubscription<PedestrianStatus>? _statusSubscription;
  StreamSubscription<UserAccelerometerEvent>? _motionSubscription;
  StreamSubscription<Position>? _positionSubscription;

  int _steps = 0;
  int _goal = 8000;
  int _baseline = -1;
  String _status = 'Checking motion';
  String _activity = 'Stopped';
  bool _loading = true;
  String _activeDay = '';

  final Map<String, int> _history = {};
  final List<double> _motionSamples = [];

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
    await _syncCloud();
    final healthSteps = await HealthSyncService.readTodaySteps();
    if (healthSteps > _steps) {
      _steps = healthSteps;
      _history[today] = healthSteps;
      await _prefs.setInt('$_historyPrefix$today', healthSteps);
    }
    await _requestPermission();
    await _updateHomeWidget();
  }

  Future<void> _loadHistory() async {
    final today = DateTime.now();
    for (var offset = 6; offset >= 0; offset--) {
      final day = today.subtract(Duration(days: offset));
      final key = _dayKey(day);
      _history[key] = _prefs.getInt('$_historyPrefix$key') ?? 0;
    }
  }

  Future<void> _syncCloud() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final firestore = FirebaseFirestore.instance;
    final profileRef = firestore.collection('users').doc(user.uid);

    final profile = await profileRef.get();
    if (profile.exists) {
      final cloudGoal = profile.data()?['dailyGoal'] as int?;
      if (cloudGoal != null) {
        _goal = cloudGoal;
        await _prefs.setInt(_goalKey, cloudGoal);
      }
    } else {
      await profileRef.set({
        'email': user.email?.toLowerCase(),
        'phone': user.phoneNumber,
        'displayName':
            user.displayName ?? user.email?.split('@').first ?? 'Stride user',
        'photoUrl': user.photoURL,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    final today = _dayKey(DateTime.now());
    final history = await profileRef.collection('history').get();
    final cloudHistory = <String, int>{};
    for (final document in history.docs) {
      final cloudSteps = (document.data()['steps'] as num?)?.toInt() ?? 0;
      cloudHistory[document.id] = cloudSteps;
    }
    for (final key in _prefs.getKeys()) {
      if (!key.startsWith(_historyPrefix)) continue;
      final day = key.substring(_historyPrefix.length);
      final localSteps = _prefs.getInt(key) ?? 0;
      final steps = max(localSteps, cloudHistory[day] ?? 0);
      _history[day] = steps;
      await _prefs.setInt(key, steps);
      await profileRef.collection('history').doc(day).set({
        'steps': steps,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    for (final entry in cloudHistory.entries) {
      final localSteps = _prefs.getInt('$_historyPrefix${entry.key}') ?? 0;
      final steps = max(localSteps, entry.value);
      _history[entry.key] = steps;
      await _prefs.setInt('$_historyPrefix${entry.key}', steps);
      await profileRef.collection('history').doc(entry.key).set({
        'steps': steps,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    _steps = max(_steps, _history[today] ?? 0);
    setState(() {});

    _goalSubscription?.cancel();
    _goalSubscription = profileRef.snapshots().listen((snapshot) {
      final cloudGoal = snapshot.data()?['dailyGoal'] as int?;
      if (cloudGoal != null && cloudGoal != _goal) {
        setState(() => _goal = cloudGoal);
        _prefs.setInt(_goalKey, cloudGoal);
      }
    });

    _historySubscription?.cancel();
    _historySubscription = profileRef.collection('history').snapshots().listen((
      snapshot,
    ) async {
      for (final change in snapshot.docChanges) {
        final document = change.doc;
        final cloudSteps = (document.data()?['steps'] as num?)?.toInt() ?? 0;
        final localSteps = _prefs.getInt('$_historyPrefix${document.id}') ?? 0;
        final steps = max(localSteps, cloudSteps);
        _history[document.id] = steps;
        await _prefs.setInt('$_historyPrefix${document.id}', steps);
        if (document.id == _dayKey(DateTime.now())) {
          setState(() => _steps = max(_steps, steps));
        }
      }
    });
  }

  Future<void> _saveCloudDay(String day, int steps) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final firestore = FirebaseFirestore.instance;
    await firestore
        .collection('users')
        .doc(user.uid)
        .collection('history')
        .doc(day)
        .set({
          'steps': steps,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

    final challenges = await firestore.collection('challenges').limit(50).get();
    for (final challenge in challenges.docs) {
      var changed = false;
      final participants =
          (challenge.data()['participants'] as List<dynamic>? ?? []).map((
            participant,
          ) {
            if (participant is Map && participant['uid'] == user.uid) {
              changed = true;
              return {
                'uid': user.uid,
                'name':
                    user.displayName ??
                    user.email?.split('@').first ??
                    'Stride user',
                'steps': steps,
              };
            }
            return Map<String, dynamic>.from(participant as Map);
          }).toList();
      if (changed) {
        await challenge.reference.update({'participants': participants});
      }
    }
  }

  Future<void> _requestPermission() async {
    final activityPermission = await Permission.activityRecognition.request();
    final motionPermission = await Permission.sensors.request();
    await Permission.locationWhenInUse.request();
    final granted = activityPermission.isGranted || motionPermission.isGranted;

    if (!granted) {
      setState(() {
        _loading = false;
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
    _motionSubscription = userAccelerometerEventStream().listen(
      _onMotion,
      onError: (_) {},
    );
    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 5,
      ),
    ).listen(_onPosition, onError: (_) {});
    setState(() {
      _loading = false;
    });
  }

  bool _hasPositionFix = false;
  String _candidateActivity = 'Stopped';
  int _activitySamples = 0;
  String _activityByMotion = 'Stopped';
  String _activityBySpeed = 'Stopped';
  final List<DateTime> _stepTimes = [];

  void _onPosition(Position position) {
    final reliable =
        position.accuracy.isFinite &&
        position.accuracy <= 12 &&
        position.speed.isFinite;
    final speed = reliable ? position.speed.toDouble() : -1.0;
    _hasPositionFix = true;
    _activityBySpeed = speed < 0 ? 'Stopped' : _activityFromSpeed(speed);
    _updateActivity();
  }

  String _activityFromSpeed(double speedMps) {
    if (speedMps < 0.45) return 'Stopped';
    if (speedMps < 1.35) return 'Walking';
    if (speedMps < 2.75) return 'Jogging';
    return 'Running';
  }

  void _onMotion(UserAccelerometerEvent event) {
    final magnitude = sqrt(
      event.x * event.x + event.y * event.y + event.z * event.z,
    );
    _motionSamples.add(magnitude);
    if (_motionSamples.length > 20) _motionSamples.removeAt(0);
    if (_motionSamples.length < 12) return;

    final mean = _motionSamples.reduce((a, b) => a + b) / _motionSamples.length;
    final variance =
        _motionSamples
            .map((sample) => pow(sample - mean, 2).toDouble())
            .reduce((a, b) => a + b) /
        _motionSamples.length;
    final intensity = sqrt(variance);

    _activityByMotion = intensity < 0.10
        ? 'Stopped'
        : intensity < 0.45
        ? 'Walking'
        : intensity < 1.05
        ? 'Jogging'
        : 'Running';
    _updateActivity();
  }

  void _updateActivity() {
    String detected;
    if (_hasPositionFix && _activityBySpeed != 'Stopped') {
      detected = _activityBySpeed;
    } else if (_stepTimes.length >= 3) {
      final now = DateTime.now();
      _stepTimes.removeWhere((time) => now.difference(time).inSeconds > 12);
      final elapsed = _stepTimes.length < 2
          ? 12.0
          : now.difference(_stepTimes.first).inSeconds.clamp(1, 12).toDouble();
      final stepsPerMinute = _stepTimes.length * 60 / elapsed;
      detected = stepsPerMinute < 45
          ? 'Stopped'
          : stepsPerMinute < 100
          ? 'Walking'
          : stepsPerMinute < 150
          ? 'Jogging'
          : 'Running';
    } else {
      detected = _activityByMotion;
    }
    if (detected == _candidateActivity) {
      _activitySamples++;
    } else {
      _candidateActivity = detected;
      _activitySamples = 1;
    }
    final required = detected == 'Stopped' ? 8 : 5;
    if (_activitySamples >= required && detected != _activity) {
      setState(() => _activity = detected);
    }
  }

  Future<void> _onStepCount(StepCount event) async {
    final today = _dayKey(DateTime.now());
    if (_activeDay != today) {
      _activeDay = today;
      _baseline = event.steps;
      _steps = 0;
    }
    if (_baseline < 0) _baseline = event.steps;
    final nextSteps = event.steps >= _baseline
        ? event.steps - _baseline
        : event.steps;
    _stepTimes.add(DateTime.now());
    if (_stepTimes.length > 30) _stepTimes.removeAt(0);
    setState(() {
      _steps = nextSteps;
      _history[today] = nextSteps;
    });
    _prefs.setInt('$_historyPrefix$today', nextSteps);
    await HealthSyncService.exportTodaySteps(nextSteps);
    await _updateHomeWidget();
    _saveCloudDay(today, nextSteps);
  }

  void _onStepCountError(Object error) {
    setState(() {
      _status = 'Unavailable';
    });
  }

  String _dayKey(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

  Future<void> _updateHomeWidget() async {
    await HomeWidget.saveWidgetData<String>(
      'stride_steps',
      NumberFormat.decimalPattern().format(_steps),
    );
    await HomeWidget.saveWidgetData<String>('stride_goal', '$_goal');
    await HomeWidget.saveWidgetData<String>(
      'stride_progress',
      '${((_steps / _goal).clamp(0.0, 1.0) * 100).round()}%',
    );
    await HomeWidget.updateWidget(
      name: 'StrideWidgetProvider',
      androidName: 'StrideWidgetProvider',
      qualifiedAndroidName: 'com.mayowa0x.stride.StrideWidgetProvider',
    );
  }

  Future<void> _setGoal(int goal) async {
    setState(() => _goal = goal);
    await _prefs.setInt(_goalKey, goal);
    await _updateHomeWidget();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'dailyGoal': goal,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
  }

  void _showGoalPicker() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF151B2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const Text(
                'Daily goal',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              for (final option in const [5000, 8000, 10000, 12000, 15000])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(NumberFormat.decimalPattern().format(option)),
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
      ),
    );
  }

  @override
  void dispose() {
    _goalSubscription?.cancel();
    _historySubscription?.cancel();
    _stepSubscription?.cancel();
    _statusSubscription?.cancel();
    _motionSubscription?.cancel();
    _positionSubscription?.cancel();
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
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                DateFormat(
                                  'EEEE, MMM d',
                                ).format(DateTime.now()),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.52),
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Your stride',
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.7,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 48,
                          height: 48,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              colors: [Color(0xFF6EE7A8), Color(0xFF8EA7FF)],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(
                                  0xFF6EE7A8,
                                ).withValues(alpha: 0.16),
                                blurRadius: 18,
                              ),
                            ],
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const SettingsScreen(),
                                ),
                              );
                            },
                            child: const CircleAvatar(
                              backgroundColor: Color(0xFF151B2E),
                              child: Icon(
                                Icons.person_rounded,
                                color: Color(0xFF8EA7FF),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF1B2A42), Color(0xFF151B2E)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        border: Border.all(color: Colors.white10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.18),
                            blurRadius: 30,
                            offset: const Offset(0, 14),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          SizedBox(
                            width: 188,
                            height: 188,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                SizedBox(
                                  width: 188,
                                  height: 188,
                                  child: CircularProgressIndicator(
                                    value: progress,
                                    strokeWidth: 13,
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
                                      NumberFormat.decimalPattern().format(
                                        _steps,
                                      ),
                                      style: const TextStyle(
                                        fontSize: 43,
                                        height: 1,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -1,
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
                          const SizedBox(height: 14),
                          Text(
                            '${(_goal - _steps).clamp(0, _goal)} steps to goal',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.68),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.tonal(
                            onPressed: _showGoalPicker,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(
                                0xFF6EE7A8,
                              ).withValues(alpha: 0.12),
                              foregroundColor: const Color(0xFF6EE7A8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text('Goal  ·  $_goal'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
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
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => InsightsScreen(
                                  steps: _steps,
                                  goal: _goal,
                                  history: _history,
                                ),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.auto_awesome_rounded,
                            size: 18,
                            color: Color(0xFF6EE7A8),
                          ),
                          label: const Text(
                            'Insights',
                            style: TextStyle(color: Color(0xFF6EE7A8)),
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
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: _WeekChart(history: _history, goal: _goal),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _StatusCard(
                            icon: Icons.bolt_rounded,
                            label: 'Activity',
                            value: _activity,
                            color: _activityColor(_activity),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _StatusCard(
                            icon: Icons.sensors_rounded,
                            label: 'Sensor',
                            value: _status,
                            color: const Color(0xFF8EA7FF),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const RoutesScreen(),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF151B2E),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: const Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: Color(0xFF1B2A42),
                              child: Icon(
                                Icons.route_rounded,
                                color: Color(0xFF8EA7FF),
                              ),
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Walking routes',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    'Record a route and view your history',
                                    style: TextStyle(
                                      color: Colors.white54,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: Colors.white38,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const HealthScreen(),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF151B2E),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: const Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: Color(0xFF1B2A42),
                              child: Icon(
                                Icons.favorite_rounded,
                                color: Color(0xFFFF7A90),
                              ),
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Health sync',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    'Connect Health Connect or Apple Health',
                                    style: TextStyle(
                                      color: Colors.white54,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: Colors.white38,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Color _activityColor(String activity) {
    switch (activity) {
      case 'Running':
        return const Color(0xFFFF7A90);
      case 'Jogging':
        return const Color(0xFFFFB86B);
      case 'Walking':
        return const Color(0xFF6EE7A8);
      default:
        return Colors.white54;
    }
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
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF151B2E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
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
                if (index < 0 || index > 6) return const SizedBox.shrink();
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
