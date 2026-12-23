import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:cloud_firestore/cloud_firestore.dart';

class ReminderService {
  static final _notifications = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> initialize() async {
    if (_initialized) return;
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Africa/Lagos'));

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings();
    await _notifications.initialize(
      settings: const InitializationSettings(android: android, iOS: ios),
    );

    FirebaseMessaging.onMessage.listen((message) {
      final notification = message.notification;
      if (notification == null) return;
      showNow(notification.title ?? 'Stride', notification.body ?? '');
    });

    _initialized = true;
  }

  static Future<bool> requestPermission() async {
    if (Platform.isAndroid) {
      final android = _notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final granted = await android?.requestNotificationsPermission();
      return granted ?? false;
    }
    final ios = _notifications
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    final granted = await ios?.requestPermissions(
      alert: true,
      badge: true,
      sound: true,
    );
    return granted ?? false;
  }

  static Future<void> showNow(String title, String body) async {
    await _notifications.show(
      id: DateTime.now().millisecondsSinceEpoch.remainder(2147483647),
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'stride_activity',
          'Stride activity',
          channelDescription: 'Goals, streaks, and challenge reminders',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  static Future<void> syncDailyReminders({
    required bool goalEnabled,
    required bool streakEnabled,
    required bool challengeEnabled,
  }) async {
    await _notifications.cancel(id: 1001);
    await _notifications.cancel(id: 1002);
    await _notifications.cancel(id: 1003);

    if (goalEnabled) {
      await _scheduleDaily(
        id: 1001,
        hour: 8,
        title: 'Start your Stride',
        body: 'A short walk is all it takes to start your daily goal.',
      );
    }
    if (streakEnabled) {
      await _scheduleDaily(
        id: 1002,
        hour: 19,
        title: 'Protect your streak',
        body:
            'You are close to completing today’s goal. Keep your streak alive.',
      );
    }
    if (challengeEnabled) {
      await _scheduleDaily(
        id: 1003,
        hour: 18,
        title: 'Challenge update',
        body: 'Check the leaderboard and move up in today’s challenge.',
      );
    }
  }

  static Future<void> _scheduleDaily({
    required int id,
    required int hour,
    required String title,
    required String body,
  }) async {
    var date = tz.TZDateTime.now(tz.local).add(const Duration(minutes: 5));
    date = tz.TZDateTime(tz.local, date.year, date.month, date.day, hour);
    if (date.isBefore(tz.TZDateTime.now(tz.local))) {
      date = date.add(const Duration(days: 1));
    }
    await _notifications.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: date,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'stride_reminders',
          'Stride reminders',
          channelDescription: 'Daily goal and challenge reminders',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  static Future<void> syncPushToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(alert: true, badge: true, sound: true);
    messaging.onRegistered.listen((registrationId) async {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'pushRegistrationId': registrationId,
        'pushRegistrationUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
    await messaging.register();
  }
}
