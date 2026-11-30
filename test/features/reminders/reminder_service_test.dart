import 'package:ceila/core/database/app_database.dart';
import 'package:ceila/core/database/tables.dart';
import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:ceila/features/reminders/data/reminder_service.dart';
import 'package:ceila/features/settings/data/settings_repository.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class _MockNotifications extends Mock
    implements FlutterLocalNotificationsPlugin {}

void main() {
  late AppDatabase db;
  late _MockNotifications plugin;
  late ReminderService service;
  final now = DateTime.now();

  Future<int> addEntry(
    EntryType type,
    String title, {
    DateTime? due,
    bool done = false,
  }) {
    return db
        .into(db.entries)
        .insert(
          EntriesCompanion.insert(
            type: type,
            title: title,
            dueDate: Value(due),
            isDone: Value(done),
          ),
        );
  }

  setUpAll(() {
    tz_data.initializeTimeZones();
    registerFallbackValue(const InitializationSettings());
    registerFallbackValue(const NotificationDetails());
    registerFallbackValue(tz.TZDateTime.now(tz.UTC));
    registerFallbackValue(AndroidScheduleMode.inexactAllowWhileIdle);
  });

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    plugin = _MockNotifications();
    service = ReminderService(db, SettingsRepository(), plugin);

    when(
      () => plugin.initialize(
        any(),
        onDidReceiveNotificationResponse: any(
          named: 'onDidReceiveNotificationResponse',
        ),
        onDidReceiveBackgroundNotificationResponse: any(
          named: 'onDidReceiveBackgroundNotificationResponse',
        ),
      ),
    ).thenAnswer((_) async => true);
    when(
      () => plugin.zonedSchedule(
        any(),
        any(),
        any(),
        any(),
        any(),
        androidScheduleMode: any(named: 'androidScheduleMode'),
        payload: any(named: 'payload'),
        matchDateTimeComponents: any(named: 'matchDateTimeComponents'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => plugin.show(
        any(),
        any(),
        any(),
        any(),
        payload: any(named: 'payload'),
      ),
    ).thenAnswer((_) async {});
    when(() => plugin.cancel(any(), tag: any(named: 'tag')))
        .thenAnswer((_) async {});
    when(() => plugin.cancelAllPendingNotifications()).thenAnswer((_) async {});
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await db.close();
  });

  group('database queries', () {
    test('getOverdueTasks returns only unfinished tasks past due', () async {
      await addEntry(
        EntryType.task,
        'Terlambat',
        due: now.subtract(const Duration(hours: 2)),
      );
      await addEntry(
        EntryType.task,
        'Selesai',
        due: now.subtract(const Duration(hours: 2)),
        done: true,
      );
      await addEntry(
        EntryType.task,
        'Belum waktunya',
        due: now.add(const Duration(hours: 2)),
      );
      await addEntry(EntryType.task, 'Tanpa tenggat');
      await addEntry(
        EntryType.maintenance,
        'Ganti oli',
        due: now.subtract(const Duration(days: 1)),
      );

      final rows = await db.getOverdueTasks(now);

      expect(rows.map((r) => r.title), ['Terlambat']);
    });

    test('getOverdueTasks uses the time it is given', () async {
      await addEntry(
        EntryType.task,
        'Nanti',
        due: now.add(const Duration(hours: 1)),
      );

      expect(await db.getOverdueTasks(now), isEmpty);
      final later = await db.getOverdueTasks(now.add(const Duration(hours: 2)));
      expect(later.map((r) => r.title), ['Nanti']);
    });

    test('getUpcomingDueEntries returns unfinished future entries', () async {
      await addEntry(
        EntryType.task,
        'Tugas',
        due: now.add(const Duration(hours: 1)),
      );
      await addEntry(
        EntryType.maintenance,
        'Servis',
        due: now.add(const Duration(days: 3)),
      );
      await addEntry(
        EntryType.task,
        'Selesai',
        due: now.add(const Duration(hours: 1)),
        done: true,
      );
      await addEntry(
        EntryType.task,
        'Lewat',
        due: now.subtract(const Duration(hours: 1)),
      );

      final rows = await db.getUpcomingDueEntries(now);

      expect(rows.map((r) => r.title), ['Tugas', 'Servis']);
    });
  });

  group('helpers', () {
    test('nextFullHour rounds up to the next hour', () {
      expect(
        nextFullHour(DateTime(2026, 11, 30, 10, 25)),
        DateTime(2026, 11, 30, 11),
      );
      expect(
        nextFullHour(DateTime(2026, 11, 30, 23, 59)),
        DateTime(2026, 12, 1),
      );
    });

    test('doneTaskId reads the task id only from the done action', () {
      expect(
        doneTaskId(
          const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: 'done',
            payload: '7',
          ),
        ),
        7,
      );
      expect(
        doneTaskId(
          const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotification,
            payload: '7',
          ),
        ),
        isNull,
      );
    });
  });

  group('ReminderService', () {
    test(
      'shows one overdue notification per task, with a done action',
      () async {
        final id = await addEntry(
          EntryType.task,
          'Bayar listrik',
          due: now.subtract(const Duration(hours: 3)),
        );
        await addEntry(
          EntryType.task,
          'Sudah',
          due: now.subtract(const Duration(hours: 3)),
          done: true,
        );

        await service.showOverdue(now);

        final captured = verify(
          () => plugin.show(
            id,
            'Tugas terlambat',
            'Bayar listrik',
            captureAny(),
            payload: '$id',
          ),
        ).captured;
        final android = (captured.single as NotificationDetails).android!;
        expect(android.actions!.single.id, ReminderService.doneActionId);
        verifyNever(
          () => plugin.show(
            any(that: isNot(id)),
            any(),
            any(),
            any(),
            payload: any(named: 'payload'),
          ),
        );
      },
    );

    test('schedules a one-time due reminder, not a yearly one', () async {
      final due = now.add(const Duration(days: 1));
      await service.scheduleForEntry(
        EntryEntity(
          id: 4,
          type: EntryKind.task,
          title: 'Kumpul tugas',
          createdAt: now,
          dueDate: due,
        ),
      );

      final captured = verify(
        () => plugin.zonedSchedule(
          4,
          'Tenggat tugas',
          'Kumpul tugas',
          captureAny(),
          captureAny(),
          androidScheduleMode: any(named: 'androidScheduleMode'),
          payload: '4',
          matchDateTimeComponents: null,
        ),
      ).captured;
      expect(
        (captured[0] as tz.TZDateTime).millisecondsSinceEpoch,
        due.millisecondsSinceEpoch,
      );
      expect(
        (captured[1] as NotificationDetails).android!.actions!.single.id,
        'done',
      );
    });

    test('maintenance reminders have no done action', () async {
      await service.scheduleForEntry(
        EntryEntity(
          id: 9,
          type: EntryKind.maintenance,
          title: 'Ganti oli',
          createdAt: now,
          dueDate: now.add(const Duration(days: 2)),
        ),
      );

      final details =
          verify(
                () => plugin.zonedSchedule(
                  9,
                  'Jadwal perawatan',
                  any(),
                  any(),
                  captureAny(),
                  androidScheduleMode: any(named: 'androidScheduleMode'),
                  payload: any(named: 'payload'),
                  matchDateTimeComponents: any(
                    named: 'matchDateTimeComponents',
                  ),
                ),
              ).captured.single
              as NotificationDetails;
      expect(details.android!.actions, isNull);
    });

    test('skips done entries and past due dates', () async {
      await service.scheduleForEntry(
        EntryEntity(
          id: 1,
          type: EntryKind.task,
          title: 'Selesai',
          createdAt: now,
          dueDate: now.add(const Duration(hours: 1)),
          isDone: true,
        ),
      );
      await service.scheduleForEntry(
        EntryEntity(
          id: 2,
          type: EntryKind.task,
          title: 'Lewat',
          createdAt: now,
          dueDate: now.subtract(const Duration(hours: 1)),
        ),
      );

      verifyNever(
        () => plugin.zonedSchedule(
          any(),
          any(),
          any(),
          any(),
          any(),
          androidScheduleMode: any(named: 'androidScheduleMode'),
          payload: any(named: 'payload'),
          matchDateTimeComponents: any(named: 'matchDateTimeComponents'),
        ),
      );
    });

    test('does nothing when reminders are turned off', () async {
      SharedPreferences.setMockInitialValues({'reminders_enabled': false});
      await service.scheduleForEntry(
        EntryEntity(
          id: 3,
          type: EntryKind.task,
          title: 'Tugas',
          createdAt: now,
          dueDate: now.add(const Duration(hours: 1)),
        ),
      );
      await service.resync();

      verifyNever(
        () => plugin.initialize(
          any(),
          onDidReceiveNotificationResponse: any(
            named: 'onDidReceiveNotificationResponse',
          ),
          onDidReceiveBackgroundNotificationResponse: any(
            named: 'onDidReceiveBackgroundNotificationResponse',
          ),
        ),
      );
    });

    test('resync clears stale reminders and schedules upcoming ones', () async {
      final task = await addEntry(
        EntryType.task,
        'Tugas',
        due: now.add(const Duration(hours: 5)),
      );
      final service2 = await addEntry(
        EntryType.maintenance,
        'Servis',
        due: now.add(const Duration(days: 5)),
      );
      await addEntry(
        EntryType.task,
        'Lewat',
        due: now.subtract(const Duration(hours: 5)),
      );

      await service.resync();

      verifyInOrder([
        () => plugin.cancelAllPendingNotifications(),
        () => plugin.zonedSchedule(
          task,
          any(),
          any(),
          any(),
          any(),
          androidScheduleMode: any(named: 'androidScheduleMode'),
          payload: any(named: 'payload'),
          matchDateTimeComponents: any(named: 'matchDateTimeComponents'),
        ),
        () => plugin.zonedSchedule(
          service2,
          any(),
          any(),
          any(),
          any(),
          androidScheduleMode: any(named: 'androidScheduleMode'),
          payload: any(named: 'payload'),
          matchDateTimeComponents: any(named: 'matchDateTimeComponents'),
        ),
      ]);
    });
  });
}
