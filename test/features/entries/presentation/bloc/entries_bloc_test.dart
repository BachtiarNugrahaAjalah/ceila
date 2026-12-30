import 'dart:async';

import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:ceila/features/entries/domain/repositories/entries_repository.dart';
import 'package:ceila/features/entries/domain/usecases/entry_usecases.dart';
import 'package:ceila/features/entries/presentation/bloc/entries_bloc.dart';
import 'package:ceila/features/entries/presentation/bloc/entries_event_state.dart';
import 'package:ceila/features/reminders/data/reminder_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockEntriesRepository extends Mock implements EntriesRepository {}

class _MockReminderService extends Mock implements ReminderService {}

void main() {
  late _MockEntriesRepository repository;
  late _MockReminderService reminders;
  late StreamController<List<EntryEntity>> streamController;
  late EntriesBloc bloc;

  final dueTask = EntryEntity(
    id: 10,
    type: EntryKind.task,
    title: 'Bayar listrik',
    createdAt: DateTime(2026, 11, 10),
    dueDate: DateTime(2026, 12, 20, 9, 0),
    isDone: true,
  );

  setUpAll(() {
    registerFallbackValue(const WatchEntriesParams());
    registerFallbackValue(dueTask);
  });

  setUp(() {
    repository = _MockEntriesRepository();
    reminders = _MockReminderService();
    streamController = StreamController<List<EntryEntity>>.broadcast();

    when(
      () => repository.watchEntries(any()),
    ).thenAnswer((_) => streamController.stream);
    when(
      () => repository.setTaskDone(any(), any()),
    ).thenAnswer((_) async => null);
    when(() => reminders.cancel(any())).thenAnswer((_) async {});
    when(() => reminders.scheduleForEntry(any())).thenAnswer((_) async {});
    when(() => reminders.resync()).thenAnswer((_) async {});

    bloc = EntriesBloc(
      WatchEntries(repository),
      AddEntry(repository),
      UpdateEntry(repository),
      DeleteEntry(repository),
      SetTaskDone(repository),
      reminders,
    );
  });

  tearDown(() async {
    await bloc.close();
    await streamController.close();
  });

  test('cancels reminder when marking a task done', () async {
    bloc.add(const TaskToggled(10, true));
    await Future<void>.delayed(Duration.zero);

    verify(() => repository.setTaskDone(10, true)).called(1);
    verify(() => reminders.cancel(10)).called(1);
    verifyNever(() => reminders.scheduleForEntry(any()));
  });

  test('schedules spawned recurring task when completing a recurring task', () async {
    final spawned = dueTask.copyWith(
      id: 11,
      isDone: false,
      dueDate: DateTime(2026, 12, 27, 9, 0),
      reminderMode: TaskReminderMode.recurringTask,
      recurrenceRule: TaskRecurrence.weekly,
    );
    when(() => repository.setTaskDone(10, true)).thenAnswer((_) async => spawned);

    bloc.add(const TaskToggled(10, true));
    await Future<void>.delayed(Duration.zero);

    verify(() => reminders.cancel(10)).called(1);
    verify(() => reminders.scheduleForEntry(spawned)).called(1);
  });

  test('reschedules reminder when unchecking a task in state', () async {
    bloc.add(const EntriesStarted());
    await Future<void>.delayed(Duration.zero); // let the bloc subscribe
    streamController.add([dueTask]);
    await Future<void>.delayed(Duration.zero);

    bloc.add(const TaskToggled(10, false));
    await Future<void>.delayed(Duration.zero);

    verify(() => repository.setTaskDone(10, false)).called(1);
    final scheduled =
        verify(() => reminders.scheduleForEntry(captureAny())).captured.single
            as EntryEntity;
    expect(scheduled.id, 10);
    expect(scheduled.isDone, isFalse);
    verifyNever(() => reminders.cancel(any()));
  });

  test('resyncs reminders when unchecking a task not in state', () async {
    bloc.add(const TaskToggled(99, false));
    await Future<void>.delayed(Duration.zero);

    verify(() => repository.setTaskDone(99, false)).called(1);
    verify(() => reminders.resync()).called(1);
  });
}
