import 'package:ceila/core/database/app_database.dart';
import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:ceila/features/overlay/data/quick_add_store.dart';
import 'package:ceila/features/reminders/data/reminder_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockReminders extends Mock implements ReminderService {}

void main() {
  late AppDatabase db;
  late _MockReminders reminders;
  late DatabaseQuickAddStore store;

  EntryEntity task(String title, {DateTime? due}) => EntryEntity(
    type: EntryKind.task,
    title: title,
    createdAt: DateTime(2026, 12, 30),
    dueDate: due,
  );

  setUpAll(() => registerFallbackValue(task('x')));

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    reminders = _MockReminders();
    when(() => reminders.scheduleForEntry(any())).thenAnswer((_) async {});
    when(() => reminders.cancel(any())).thenAnswer((_) async {});
    store = DatabaseQuickAddStore(db, reminders);
  });

  tearDown(() => store.close());

  test('saves without the main app and schedules the reminder', () async {
    await store.add(task('Galon', due: DateTime(2027)));

    expect((await store.openTasks()).single.title, 'Galon');
    final scheduled =
        verify(() => reminders.scheduleForEntry(captureAny())).captured.single
            as EntryEntity;
    expect(scheduled.id, isNotNull);
  });

  test('a reminder failure does not lose the entry', () async {
    when(() => reminders.scheduleForEntry(any()))
        .thenThrow(ArgumentError('plugin is gone'));
    await store.add(task('Galon'));
    expect(await store.openTasks(), hasLength(1));
  });

  test('lists tasks with the nearest due date first', () async {
    await store.add(task('tanpa tenggat'));
    await store.add(task('nanti', due: DateTime(2027, 2)));
    await store.add(task('segera', due: DateTime(2027, 1)));
    expect((await store.openTasks()).map((t) => t.title), [
      'segera',
      'nanti',
      'tanpa tenggat',
    ]);
  });

  test('completes a task and cancels its reminder', () async {
    await store.add(task('Galon'));
    final id = (await store.openTasks()).single.id!;
    await store.complete(id);
    expect(await store.openTasks(), isEmpty);
    verify(() => reminders.cancel(id)).called(1);
  });
}
