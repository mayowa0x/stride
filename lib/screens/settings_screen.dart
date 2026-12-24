import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'social_screen.dart';
import '../services/reminder_service.dart';
import '../theme_controller.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _name = TextEditingController();
  bool _loading = true;
  bool _privateProfile = false;
  bool _challengeInvites = true;
  bool _goalNotifications = true;
  bool _streakNotifications = true;
  bool _metricMode = false;
  String _themeLabel = 'Stride dark';

  User get _user => FirebaseAuth.instance.currentUser!;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final profile = await FirebaseFirestore.instance
        .collection('users')
        .doc(_user.uid)
        .get();
    final data = profile.data();
    setState(() {
      _name.text =
          data?['displayName'] as String? ?? _user.displayName ?? 'Stride user';
      _privateProfile =
          data?['privateProfile'] as bool? ??
          prefs.getBool('stride.private_profile') ??
          false;
      _challengeInvites = prefs.getBool('stride.challenge_invites') ?? true;
      _goalNotifications = prefs.getBool('stride.goal_notifications') ?? true;
      _streakNotifications =
          prefs.getBool('stride.streak_notifications') ?? true;
      _metricMode = prefs.getBool('stride.metric_mode') ?? false;
      _themeLabel = prefs.getString('stride.theme') ?? 'Stride dark';
      _loading = false;
    });
    strideThemeController.applyLabel(_themeLabel);
  }

  Future<void> _saveProfile() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    await _user.updateDisplayName(name);
    await FirebaseFirestore.instance.collection('users').doc(_user.uid).set({
      'displayName': name,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await strideThemeController.setTheme(_themeLabel);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Profile updated')));
  }

  Future<void> _savePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('stride.private_profile', _privateProfile);
    await prefs.setBool('stride.challenge_invites', _challengeInvites);
    await prefs.setBool('stride.goal_notifications', _goalNotifications);
    await prefs.setBool('stride.streak_notifications', _streakNotifications);
    await prefs.setBool('stride.metric_mode', _metricMode);
    await prefs.setString('stride.theme', _themeLabel);
    await FirebaseFirestore.instance.collection('users').doc(_user.uid).set({
      'privateProfile': _privateProfile,
      'challengeInvites': _challengeInvites,
      'goalNotifications': _goalNotifications,
      'streakNotifications': _streakNotifications,
      'metricMode': _metricMode,
      'theme': _themeLabel,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> _syncReminderPreferences() async {
    final granted = await ReminderService.requestPermission();
    if (!granted) return;
    await _savePreferences();
    await ReminderService.syncDailyReminders(
      goalEnabled: _goalNotifications,
      streakEnabled: _streakNotifications,
      challengeEnabled: _challengeInvites,
    );
  }

  Future<void> _exportData() async {
    final prefs = await SharedPreferences.getInstance();
    final history = <String, int>{};
    for (final key in prefs.getKeys()) {
      if (key.startsWith('stride.history.') && prefs.get(key) is int) {
        history[key.substring('stride.history.'.length)] =
            prefs.getInt(key) ?? 0;
      }
    }
    final export = StringBuffer()
      ..writeln('Stride data export')
      ..writeln('Exported: ${DateTime.now().toIso8601String()}')
      ..writeln('Profile: ${_name.text.trim()}')
      ..writeln()
      ..writeln('Date,Steps');
    for (final entry
        in history.entries.toList()..sort((a, b) => b.key.compareTo(a.key))) {
      export.writeln('${entry.key},${entry.value}');
    }
    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}/stride-history-${DateTime.now().millisecondsSinceEpoch}.csv',
    );
    await file.writeAsString(export.toString());
    if (!mounted) return;
    await SharePlus.instance.share(
      ShareParams(
        text: export.toString(),
        subject: 'Stride data export',
        files: [XFile(file.path)],
      ),
    );
  }

  Future<void> _showHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final history = <String, int>{};
    for (final key in prefs.getKeys()) {
      if (key.startsWith('stride.history.')) {
        final day = key.substring('stride.history.'.length);
        history[day] = prefs.getInt(key) ?? 0;
      }
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF151B2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        final entries = history.entries.toList()
          ..sort((a, b) => b.key.compareTo(a.key));
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.72,
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
                  child: Row(
                    children: [
                      Icon(Icons.history_rounded),
                      SizedBox(width: 10),
                      Text(
                        'Step history',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: entries.isEmpty
                      ? const Center(
                          child: Text(
                            'No local history yet',
                            style: TextStyle(color: Colors.white54),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                          itemCount: entries.length,
                          separatorBuilder: (_, _) =>
                              const Divider(color: Colors.white10),
                          itemBuilder: (_, index) {
                            final entry = entries[index];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(entry.key),
                              trailing: Text(
                                '${entry.value} steps',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _clearLocalHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear local history?'),
        content: const Text(
          'This removes cached steps and routes from this device. Cloud data is not deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith('stride.history.') || key == 'stride.saved_routes') {
        await prefs.remove(key);
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Local history cleared')));
  }

  Future<void> _signOut() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/auth', (_) => false);
  }

  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete account?'),
        content: const Text(
          'This signs you out and requests account deletion. Firebase may require a recent sign-in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF7A90),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(_user.uid)
          .delete();
      await _user.delete();
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil('/auth', (_) => false);
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.code == 'requires-recent-login'
                ? 'Please sign out and sign in again before deleting your account.'
                : error.message ?? 'Account could not be deleted.',
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final user = _user;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text(
          'Profile & settings',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                colors: [Color(0xFF1B2A42), Color(0xFF151B2E)],
              ),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              children: [
                Container(
                  width: 70,
                  height: 70,
                  padding: const EdgeInsets.all(3),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [Color(0xFF6EE7A8), Color(0xFF8EA7FF)],
                    ),
                  ),
                  child: CircleAvatar(
                    backgroundColor: const Color(0xFF151B2E),
                    child: Text(
                      _name.text.isEmpty ? 'S' : _name.text[0].toUpperCase(),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _name.text,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        user.email ?? user.phoneNumber ?? 'Stride member',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const _SectionTitle(title: 'Profile'),
          TextField(
            controller: _name,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Display name',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _saveProfile,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            child: const Text('Save profile'),
          ),
          const SizedBox(height: 18),
          const _SectionTitle(title: 'Preferences'),
          _SettingsCard(
            children: [
              SwitchListTile(
                value: _privateProfile,
                onChanged: (value) {
                  setState(() => _privateProfile = value);
                  _savePreferences();
                },
                title: const Text('Private profile'),
                subtitle: const Text('Hide your profile from new searches'),
                secondary: const Icon(Icons.lock_outline_rounded),
              ),
              SwitchListTile(
                value: _challengeInvites,
                onChanged: (value) {
                  setState(() => _challengeInvites = value);
                  _syncReminderPreferences();
                },
                title: const Text('Challenge invitations'),
                subtitle: const Text('Allow friends to invite you'),
                secondary: const Icon(Icons.emoji_events_outlined),
              ),
              SwitchListTile(
                value: _goalNotifications,
                onChanged: (value) {
                  setState(() => _goalNotifications = value);
                  _syncReminderPreferences();
                },
                title: const Text('Goal reminders'),
                subtitle: const Text('Use preference for future reminders'),
                secondary: const Icon(Icons.notifications_none_rounded),
              ),
              SwitchListTile(
                value: _streakNotifications,
                onChanged: (value) {
                  setState(() => _streakNotifications = value);
                  _syncReminderPreferences();
                },
                title: const Text('Streak reminders'),
                subtitle: const Text('Protect today’s activity streak'),
                secondary: const Icon(Icons.local_fire_department_outlined),
              ),
              SwitchListTile(
                value: _metricMode,
                onChanged: (value) {
                  setState(() => _metricMode = value);
                  _savePreferences();
                },
                title: const Text('Metric units'),
                subtitle: const Text('Use kilometres and kilograms'),
                secondary: const Icon(Icons.straighten_rounded),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const _SectionTitle(title: 'Appearance'),
          _SettingsCard(
            children: [
              RadioGroup<String>(
                groupValue: _themeLabel,
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _themeLabel = value);
                  strideThemeController.setTheme(value);
                  _savePreferences();
                },
                child: Column(
                  children: [
                    for (final label in const [
                      'Stride dark',
                      'Midnight',
                      'Light',
                      'Ocean',
                      'Forest',
                      'Sunset',
                      'System',
                    ])
                      RadioListTile<String>(
                        value: label,
                        title: Text(label),
                        secondary: const Icon(Icons.palette_outlined),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const _SectionTitle(title: 'Social'),
          _SettingsCard(
            children: [
              ListTile(
                leading: const Icon(Icons.groups_rounded),
                title: const Text('Manage friends'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SocialScreen()),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 18),
          const _SectionTitle(title: 'Data & account'),
          _SettingsCard(
            children: [
              ListTile(
                leading: const Icon(Icons.history_rounded),
                title: const Text('View step history'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _showHistory,
              ),
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: const Text('Export local data'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _exportData,
              ),
              ListTile(
                leading: const Icon(Icons.delete_sweep_outlined),
                title: const Text('Clear local history'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _clearLocalHistory,
              ),
              ListTile(
                leading: const Icon(Icons.logout_rounded),
                title: const Text('Sign out'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _signOut,
              ),
              ListTile(
                leading: const Icon(
                  Icons.no_accounts_outlined,
                  color: Color(0xFFFF7A90),
                ),
                title: const Text(
                  'Delete account',
                  style: TextStyle(color: Color(0xFFFF7A90)),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _deleteAccount,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          color: Colors.white54,
          fontSize: 13,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF151B2E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(children: children),
    );
  }
}
