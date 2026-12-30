import 'package:drift/drift.dart';

enum EntryType { task, income, expense, maintenance }

enum ReminderMode { repeatReminder, recurringTask }

enum RecurrenceRule { daily, weekly, monthly }

enum ChatRole { user, assistant }

enum MemoryCategory { preference, fact, habit, finance, vehicle }

class Vehicles extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 60)();
  IntColumn get currentKm => integer().withDefault(const Constant(0))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
}

class Entries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get type => textEnum<EntryType>()();
  TextColumn get title => text().withLength(min: 1, max: 120)();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get dueDate => dateTime().nullable()();
  BoolColumn get isDone => boolean().withDefault(const Constant(false))();
  TextColumn get reminderMode => textEnum<ReminderMode>().nullable()();
  TextColumn get recurrenceRule => textEnum<RecurrenceRule>().nullable()();
  IntColumn get amount => integer().nullable()();
  TextColumn get category => text().nullable()();
  IntColumn get vehicleId => integer().nullable().references(Vehicles, #id)();
  IntColumn get odometerKm => integer().nullable()();
  IntColumn get nextKm => integer().nullable()();
}

class ChatMessages extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get role => textEnum<ChatRole>()();
  TextColumn get content => text()();
  TextColumn get actionSummary => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class AssistantMemories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get key => text().withLength(min: 1, max: 60)();
  TextColumn get content => text().withLength(min: 1, max: 280)();
  TextColumn get category =>
      textEnum<MemoryCategory>().withDefault(const Constant('fact'))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
