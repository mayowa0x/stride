import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';

int calculateDailyStreak({
  required Map<String, int> history,
  required int goal,
  required DateTime today,
}) {
  var day = DateTime(today.year, today.month, today.day);
  final todayKey = DateFormat('yyyy-MM-dd').format(day);
  if ((history[todayKey] ?? 0) < goal) {
    day = day.subtract(const Duration(days: 1));
  }

  var streak = 0;
  for (var index = 0; index < 365; index++) {
    final key = DateFormat('yyyy-MM-dd').format(day);
    if ((history[key] ?? 0) < goal) break;
    streak++;
    day = day.subtract(const Duration(days: 1));
  }
  return streak;
}

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({
    super.key,
    required this.steps,
    required this.goal,
    required this.history,
  });

  final int steps;
  final int goal;
  final Map<String, int> history;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  final _screenshotController = ScreenshotController();
  bool _sharing = false;

  int get _streak {
    return calculateDailyStreak(
      history: widget.history,
      goal: widget.goal,
      today: DateTime.now(),
    );
  }

  List<_Achievement> get _achievements {
    final best = widget.history.values.fold(
      widget.steps,
      (maximum, steps) => steps > maximum ? steps : maximum,
    );
    final total = widget.history.values.fold(0, (sum, steps) => sum + steps);
    return [
      _Achievement(
        title: 'First 5K',
        description: 'Reach 5,000 steps in one day',
        icon: Icons.directions_walk_rounded,
        unlocked: best >= 5000,
        progress: (best / 5000).clamp(0.0, 1.0),
      ),
      _Achievement(
        title: 'Goal Getter',
        description: 'Complete your daily goal',
        icon: Icons.flag_rounded,
        unlocked: widget.steps >= widget.goal,
        progress: (widget.steps / widget.goal).clamp(0.0, 1.0),
      ),
      _Achievement(
        title: 'Three-Day Flow',
        description: 'Hit your goal for 3 days',
        icon: Icons.local_fire_department_rounded,
        unlocked: _streak >= 3,
        progress: (_streak / 3).clamp(0.0, 1.0),
      ),
      _Achievement(
        title: '50K Week',
        description: 'Log 50,000 steps this week',
        icon: Icons.emoji_events_rounded,
        unlocked: total >= 50000,
        progress: (total / 50000).clamp(0.0, 1.0),
      ),
    ];
  }

  Future<void> _shareRecap() async {
    setState(() => _sharing = true);
    try {
      final bytes = await _screenshotController.capture(
        pixelRatio: 2,
        delay: const Duration(milliseconds: 200),
      );
      if (bytes == null) return;
      final directory = await getTemporaryDirectory();
      final file = File(
        '${directory.path}/stride-recap-${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(bytes);
      await SharePlus.instance.share(
        ShareParams(
          text:
              'My Stride recap: ${NumberFormat.decimalPattern().format(widget.steps)} steps today!',
          files: [XFile(file.path)],
        ),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final distance = widget.steps * 0.000762;
    final calories = (widget.steps * 0.04).round();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text(
          'Your insights',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'Share recap',
            onPressed: _sharing ? null : _shareRecap,
            icon: _sharing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.share_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Screenshot(
            controller: _screenshotController,
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: const LinearGradient(
                  colors: [Color(0xFF1B2A42), Color(0xFF151B2E)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(color: Colors.white10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'TODAY WITH STRIDE',
                    style: TextStyle(
                      color: Color(0xFF6EE7A8),
                      letterSpacing: 1.8,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    NumberFormat.decimalPattern().format(widget.steps),
                    style: const TextStyle(
                      fontSize: 52,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -2,
                    ),
                  ),
                  const Text(
                    'steps',
                    style: TextStyle(color: Colors.white54, fontSize: 16),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: _RecapMetric(
                          icon: Icons.route_rounded,
                          value: '${distance.toStringAsFixed(2)} km',
                          label: 'Distance',
                        ),
                      ),
                      Expanded(
                        child: _RecapMetric(
                          icon: Icons.local_fire_department_rounded,
                          value: '$calories kcal',
                          label: 'Calories',
                        ),
                      ),
                      Expanded(
                        child: _RecapMetric(
                          icon: Icons.local_fire_department_outlined,
                          value: '$_streak days',
                          label: 'Streak',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Achievements',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                '${_achievements.where((item) => item.unlocked).length}/${_achievements.length}',
                style: const TextStyle(
                  color: Color(0xFF6EE7A8),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final achievement in _achievements)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF151B2E),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: achievement.unlocked
                      ? const Color(0xFF6EE7A8).withValues(alpha: 0.35)
                      : Colors.white10,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: achievement.unlocked
                          ? const Color(0xFF6EE7A8).withValues(alpha: 0.14)
                          : Colors.white.withValues(alpha: 0.05),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      achievement.icon,
                      color: achievement.unlocked
                          ? const Color(0xFF6EE7A8)
                          : Colors.white38,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          achievement.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          achievement.description,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: achievement.progress,
                            minHeight: 5,
                            backgroundColor: Colors.white10,
                            color: achievement.unlocked
                                ? const Color(0xFF6EE7A8)
                                : const Color(0xFF8EA7FF),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (achievement.unlocked) ...[
                    const SizedBox(width: 10),
                    const Icon(
                      Icons.check_circle_rounded,
                      color: Color(0xFF6EE7A8),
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

class _Achievement {
  const _Achievement({
    required this.title,
    required this.description,
    required this.icon,
    required this.unlocked,
    required this.progress,
  });

  final String title;
  final String description;
  final IconData icon;
  final bool unlocked;
  final double progress;
}

class _RecapMetric extends StatelessWidget {
  const _RecapMetric({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: const Color(0xFF8EA7FF)),
        const SizedBox(height: 7),
        Text(
          value,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 11),
        ),
      ],
    );
  }
}
