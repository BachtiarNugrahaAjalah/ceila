import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/database/app_database.dart';
import '../../../core/database/tables.dart';
import '../../entries/data/models/entry_mapper.dart';
import '../../entries/domain/entities/entry_entity.dart';
import '../../settings/data/settings_repository.dart';

/// Schedules due-date reminders, and repeats a reminder every hour for each
/// overdue task until it is marked done.
///
/// Every notification uses the entry's id, so the due reminder and the hourly
/// overdue reminders for one task replace each other instead of piling up.
class ReminderService {
  static const overdueCheckAlarmId = 1;
  static const doneActionId = 'done';

  static bool get isPlatformSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final AppDatabase db;
  final SettingsRepository settings;
  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

  ReminderService(
    this.db,
    this.settings, [
    FlutterLocalNotificationsPlugin? plugin,
  ]) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  Future<void> init() async {
    if (!isPlatformSupported || _initialized) return;
    tz.initializeTimeZones();
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _plugin.initialize(
      const InitializationSettings(android: android),
      onDidReceiveNotificationResponse: _onResponse,
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );
    _initialized = true;
  }

  /// Called on app start and when reminders are turned on.
  Future<void> start() async {
    if (!isPlatformSupported) return;
    if (!await settings.getRemindersEnabled()) return;
    try {
      await init();
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      await resync();
      await _registerOverdueCheck();
    } on PlatformException catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stackTrace),
      );
    }
  }

  /// Called when reminders are turned off.
  Future<void> stop() async {
    if (!isPlatformSupported) return;
    await init();
    await AndroidAlarmManager.initialize();
    await AndroidAlarmManager.cancel(overdueCheckAlarmId);
    await _plugin.cancelAll();
  }

  /// Rebuilds every pending due-date reminder from the database, e.g. after
  /// start-up or restoring a backup (which changes entry ids).
  Future<void> resync() async {
    if (!isPlatformSupported) return;
    if (!await settings.getRemindersEnabled()) return;
    await init();
    await _plugin.cancelAllPendingNotifications();
    final now = DateTime.now();
    for (final row in await db.getUpcomingDueEntries(now)) {
      await _scheduleDue(
        id: row.id,
        isTask: row.type == EntryType.task,
        title: row.title,
        dueDate: row.dueDate!,
        now: now,
      );
    }
  }

  Future<void> scheduleForEntry(EntryEntity entry) async {
    if (!isPlatformSupported) return;
    if (!await settings.getRemindersEnabled()) return;
    if (entry.dueDate == null || entry.id == null || entry.isDone) return;
    await init();
    await _scheduleDue(
      id: entry.id!,
      isTask: entry.type == EntryKind.task,
      title: entry.title,
      dueDate: entry.dueDate!,
      now: DateTime.now(),
    );
  }

  /// Shows (or refreshes) one notification per overdue task.
  Future<void> showOverdue(DateTime now) async {
    if (!isPlatformSupported) return;
    await init();
    for (final row in await db.getOverdueTasks(now)) {
      await _plugin.show(
        row.id,
        'Tugas terlambat',
        row.title,
        _details(
          channelId: 'ceila_overdue',
          channelName: 'Tugas terlambat',
          channelDescription: 'Diulang tiap jam sampai tugas ditandai selesai',
          withDoneAction: true,
        ),
        payload: '${row.id}',
      );
    }
  }

  Future<void> cancel(int id) async {
    if (!isPlatformSupported) return;
    await init();
    await _plugin.cancel(id);
  }

  Future<void> _scheduleDue({
    required int id,
    required bool isTask,
    required String title,
    required DateTime dueDate,
    required DateTime now,
  }) async {
    // A past due date is handled by the hourly overdue check instead.
    if (!dueDate.isAfter(now)) {
      await _plugin.cancel(id);
      return;
    }
    await _plugin.zonedSchedule(
      id,
      isTask ? 'Tenggat tugas' : 'Jadwal perawatan',
      title,
      tz.TZDateTime.from(dueDate, tz.UTC),
      _details(
        channelId: 'ceila_due',
        channelName: 'Pengingat',
        channelDescription: 'Pengingat tenggat dan jadwal',
        withDoneAction: isTask,
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: '$id',
    );
  }

  Future<void> _registerOverdueCheck() async {
    await AndroidAlarmManager.initialize();
    // Starting on the hour keeps the same rhythm when this is registered
    // again on the next app start, instead of pushing the next check back.
    await AndroidAlarmManager.periodic(
      const Duration(hours: 1),
      overdueCheckAlarmId,
      overdueCheckCallback,
      startAt: nextFullHour(DateTime.now()),
      allowWhileIdle: true,
      wakeup: true,
      rescheduleOnReboot: true,
    );
  }

  void _onResponse(NotificationResponse response) {
    final id = doneTaskId(response);
    if (id == null) return;
    unawaited(_completeFromNotification(id));
  }

  Future<void> _completeFromNotification(int id) async {
    final next = await db.completeTask(id);
    await _plugin.cancel(id);
    if (next != null) {
      await scheduleForEntry(entryFromRow(next));
    }
  }

  static NotificationDetails _details({
    required String channelId,
    required String channelName,
    required String channelDescription,
    required bool withDoneAction,
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        actions: withDoneAction
            ? const [AndroidNotificationAction(doneActionId, 'Tandai selesai')]
            : null,
      ),
    );
  }
}

/// The start of the hour after [now].
@visibleForTesting
DateTime nextFullHour(DateTime now) =>
    DateTime(now.year, now.month, now.day, now.hour + 1);

/// The task id when [response] is a "Tandai selesai" tap, otherwise null.
@visibleForTesting
int? doneTaskId(NotificationResponse response) {
  if (response.actionId != ReminderService.doneActionId) return null;
  final payload = response.payload;
  return payload == null ? null : int.tryParse(payload);
}

/// Runs in a background isolate every hour, even when the app is closed.
@pragma('vm:entry-point')
Future<void> overdueCheckCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final settings = SettingsRepository();
  if (!await settings.getRemindersEnabled()) return;
  final db = AppDatabase();
  try {
    await ReminderService(db, settings).showOverdue(DateTime.now());
  } finally {
    await db.close();
  }
}

/// Handles "Tandai selesai" when the app is in the background or closed.
@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse response) async {
  final id = doneTaskId(response);
  if (id == null) return;
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final db = AppDatabase();
  try {
    final next = await db.completeTask(id);
    if (next != null) {
      await ReminderService(
        db,
        SettingsRepository(),
      ).scheduleForEntry(entryFromRow(next));
    }
  } finally {
    await db.close();
  }
}
