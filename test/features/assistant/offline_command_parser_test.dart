import 'package:ceila/core/database/tables.dart';
import 'package:ceila/features/assistant/data/offline_command_parser.dart';
import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 13, 10, 0);

  group('OfflineCommandParser', () {
    test('parses expense commands with rb/k/dot amounts', () {
      final cmd = OfflineCommandParser.parse('keluar 25rb beli kopi', now: now);
      expect(cmd, isA<OfflineAddEntryCommand>());
      final add = cmd! as OfflineAddEntryCommand;
      expect(add.type, EntryKind.expense);
      expect(add.amount, 25000);
      expect(add.title, 'Beli kopi');
      expect(add.category, 'Makan');

      final cmd2 = OfflineCommandParser.parse(
        'beli bensin 50.000',
        now: now,
      );
      final add2 = cmd2! as OfflineAddEntryCommand;
      expect(add2.type, EntryKind.expense);
      expect(add2.amount, 50000);
      expect(add2.category, 'Transportasi');
    });

    test('parses income commands with jt suffix', () {
      final cmd = OfflineCommandParser.parse('masuk 1,5jt gaji', now: now);
      final add = cmd! as OfflineAddEntryCommand;
      expect(add.type, EntryKind.income);
      expect(add.amount, 1500000);
      expect(add.category, 'Gaji');
    });

    test('parses task commands with relative Indonesian dates and times', () {
      final cmd = OfflineCommandParser.parse(
        'tugas bayar listrik besok jam 8 malam',
        now: now,
      );
      final add = cmd! as OfflineAddEntryCommand;
      expect(add.type, EntryKind.task);
      expect(add.title, 'Bayar listrik');
      expect(add.dueDate, DateTime(2026, 12, 14, 20, 0));

      final cmd2 = OfflineCommandParser.parse(
        'ingatkan kirim laporan lusa 09:30',
        now: now,
      );
      final add2 = cmd2! as OfflineAddEntryCommand;
      expect(add2.title, 'Kirim laporan');
      expect(add2.dueDate, DateTime(2026, 12, 15, 9, 30));
    });

    test('parses personal memory commands', () {
      final cmd = OfflineCommandParser.parse(
        'ingat bahwa motor utamaku Vario 160',
        now: now,
      );
      expect(cmd, isA<OfflineSaveMemoryCommand>());
      final mem = cmd! as OfflineSaveMemoryCommand;
      expect(mem.content, 'motor utamaku Vario 160');
      expect(mem.category, MemoryCategory.vehicle);
    });

    test('parses local read queries', () {
      expect(
        (OfflineCommandParser.parse('saldo bulan ini')! as OfflineQueryCommand)
            .kind,
        OfflineQueryKind.financeMonth,
      );
      expect(
        (OfflineCommandParser.parse('ada tugas terlambat?')!
                as OfflineQueryCommand)
            .kind,
        OfflineQueryKind.overdueTasks,
      );
      expect(
        (OfflineCommandParser.parse('cek jadwal servis')!
                as OfflineQueryCommand)
            .kind,
        OfflineQueryKind.vehicles,
      );
    });

    test('answers finance questions instead of recording them', () {
      for (final text in [
        'berapa pengeluaran desember 2026',
        'pengeluaran desember 2026',
        'pengeluaran lebih dari 500rb?',
      ]) {
        final cmd = OfflineCommandParser.parse(text, now: now);
        expect(cmd, isA<OfflineQueryCommand>(), reason: text);
      }
    });

    test('still records an amount next to a date', () {
      final cmd = OfflineCommandParser.parse(
        'beli baju desember 2026 150rb',
        now: now,
      );
      expect((cmd! as OfflineAddEntryCommand).amount, 150000);
    });

    test('keeps tasks that mention an amount as tasks', () {
      final cmd = OfflineCommandParser.parse(
        'tugas bayar listrik 50rb besok',
        now: now,
      );
      final add = cmd! as OfflineAddEntryCommand;
      expect(add.type, EntryKind.task);
      expect(add.title, 'Bayar listrik 50rb');
      expect(add.dueDate, DateTime(2026, 12, 14, 9));
    });

    test('reads late-night hours as after midnight', () {
      DateTime? due(String text, {DateTime? at}) =>
          (OfflineCommandParser.parse(text, now: at ?? now)!
                  as OfflineAddEntryCommand)
              .dueDate;

      expect(due('tugas tidur jam 12 malam'), DateTime(2026, 12, 14));
      expect(due('tugas tidur hari ini jam 12 malam'), DateTime(2026, 12, 14));
      expect(due('tugas ronda jam 1 malam'), DateTime(2026, 12, 14, 1));
      expect(
        due('tugas ronda jam 1 malam', at: DateTime(2026, 12, 13, 0, 30)),
        DateTime(2026, 12, 13, 1),
      );
      expect(due('tugas makan jam 7 malam'), DateTime(2026, 12, 13, 19));
    });

    test('does not guess a category from part of a word', () {
      String? category(String text) =>
          (OfflineCommandParser.parse(text, now: now)! as OfflineAddEntryCommand)
              .category;

      expect(category('bayar admin bank 5rb'), 'Lainnya');
      expect(category('bayar total arisan 50rb'), 'Lainnya');
      expect(category('beli ban 200rb'), 'Servis');
    });
  });
}
