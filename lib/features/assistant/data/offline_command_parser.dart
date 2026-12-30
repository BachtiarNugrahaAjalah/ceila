import '../../../core/database/tables.dart';
import '../../../core/utils/formatters.dart';
import '../../entries/domain/entities/entry_entity.dart';

sealed class OfflineCommand {
  const OfflineCommand();
}

class OfflineAddEntryCommand extends OfflineCommand {
  final EntryKind type;
  final String title;
  final int? amount;
  final String? category;
  final DateTime? dueDate;

  const OfflineAddEntryCommand({
    required this.type,
    required this.title,
    this.amount,
    this.category,
    this.dueDate,
  });
}

class OfflineSaveMemoryCommand extends OfflineCommand {
  final String key;
  final String content;
  final MemoryCategory category;

  const OfflineSaveMemoryCommand({
    required this.key,
    required this.content,
    required this.category,
  });
}

enum OfflineQueryKind { financeMonth, overdueTasks, openTasks, vehicles }

class OfflineQueryCommand extends OfflineCommand {
  final OfflineQueryKind kind;
  const OfflineQueryCommand(this.kind);
}

class OfflineCommandParser {
  static final _amountToken = RegExp(
    r'(?:rp\.?\s*)?(\d+(?:[.,]\d{1,3})*)\s*(jt|juta|rb|ribu|k)?\b',
    caseSensitive: false,
  );

  static final _timePattern = RegExp(
    r'(?:jam|pukul)?\s*(\d{1,2})(?:[:.](\d{2}))?\s*(pagi|siang|sore|malam)?\b',
    caseSensitive: false,
  );

  static final _taskPrefix = RegExp(
    r'^(catat\s+)?(tugas|todo|to-do|ingatkan|ingetin)\b',
    caseSensitive: false,
  );

  static final _question = RegExp(
    r'\b(berapa|apakah|kapan)\b|\?\s*$',
    caseSensitive: false,
  );

  static final _endsWithMonth = RegExp(
    r'\b(januari|februari|maret|april|mei|juni|juli|agustus|september|oktober|november|desember|jan|feb|mar|apr|jun|jul|agu|agt|sep|okt|nov|des)\s+$',
    caseSensitive: false,
  );

  /// Parses common Indonesian personal-assistant commands locally without an LLM.
  /// Returns `null` if the input is free-form chat that needs an LLM or help text.
  static OfflineCommand? parse(String input, {DateTime? now}) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    final current = now ?? DateTime.now();

    // 1. Explicit personal memory ("ingat bahwa ...", "ingat motor utamaku ...")
    if (RegExp(r'^(ingat\s+bahwa|ingat:|simpan\s+memori|catatan\s+memori)\b',
            caseSensitive: false)
        .hasMatch(trimmed)) {
      final content = trimmed
          .replaceFirst(
            RegExp(
              r'^(ingat\s+bahwa|ingat:|simpan\s+memori|catatan\s+memori)\s*',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      if (content.isNotEmpty) {
        return OfflineSaveMemoryCommand(
          key: _slugKey(content),
          content: content.length > 280 ? content.substring(0, 280) : content,
          category: _guessMemoryCategory(content.toLowerCase()),
        );
      }
    }

    // 2. Quick finance commands (must contain an amount + finance verb).
    // Tasks may mention an amount too, and questions must never add an entry.
    final isTask = _taskPrefix.hasMatch(trimmed);
    final amountMatch = isTask || _question.hasMatch(trimmed)
        ? null
        : _findAmount(trimmed);
    if (amountMatch != null) {
      final isIncome = RegExp(
        r'\b(masuk|pemasukan|terima|gaji|bonus|dapat|income)\b',
        caseSensitive: false,
      ).hasMatch(lower);
      final isExpense = RegExp(
        r'\b(keluar|pengeluaran|beli|bayar|jajan|belanja|topup|top up|expense)\b',
        caseSensitive: false,
      ).hasMatch(lower);

      if (isIncome || isExpense) {
        final type = isIncome ? EntryKind.income : EntryKind.expense;
        final cleanedTitle = _cleanFinanceTitle(trimmed, amountMatch.raw);
        final title = cleanedTitle.isEmpty
            ? (type == EntryKind.income ? 'Pemasukan' : 'Pengeluaran')
            : cleanedTitle;
        return OfflineAddEntryCommand(
          type: type,
          title: title,
          amount: amountMatch.amount,
          category: _guessCategory(type, lower),
        );
      }
    }

    // 3. Quick task creation ("tugas ...", "todo ...", "ingatkan ...")
    if (isTask) {
      final stripped = trimmed
          .replaceFirst(
            RegExp(
              r'^(catat\s+)?(tugas|todo|to-do|ingatkan|ingetin)\s*(untuk|aku|saya)?\s*',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      final (:title, :dueDate) = _extractTaskAndDueDate(stripped, current);
      if (title.isNotEmpty) {
        return OfflineAddEntryCommand(
          type: EntryKind.task,
          title: title,
          dueDate: dueDate,
        );
      }
    }

    // 4. Local read queries
    if (RegExp(r'\b(saldo|keuangan|pengeluaran|pemasukan|uang)\b')
        .hasMatch(lower)) {
      return const OfflineQueryCommand(OfflineQueryKind.financeMonth);
    }
    if (RegExp(r'\b(terlambat|telat|overdue)\b').hasMatch(lower)) {
      return const OfflineQueryCommand(OfflineQueryKind.overdueTasks);
    }
    if (RegExp(r'\b(servis|perawatan|kendaraan|oli|kilometer|km)\b')
        .hasMatch(lower)) {
      return const OfflineQueryCommand(OfflineQueryKind.vehicles);
    }
    if (RegExp(r'\b(tugas|todo|jadwal|kerjaan)\b').hasMatch(lower)) {
      return const OfflineQueryCommand(OfflineQueryKind.openTasks);
    }

    return null;
  }

  static ({int amount, String raw})? _findAmount(String text) {
    for (final match in _amountToken.allMatches(text)) {
      final rawNumber = match.group(1);
      final suffix = match.group(2)?.toLowerCase();
      if (rawNumber == null) continue;
      // Ignore standalone small numbers like times (09:00) unless suffixed or >= 100
      final start = match.start;
      final end = match.end;
      if (end < text.length && text[end] == ':') continue;
      if (start > 0 && text[start - 1] == ':') continue;

      final value = _parseNumberWithSuffix(rawNumber, suffix);
      // "desember 2026" is a date, not Rp 2.026.
      final isYear =
          suffix == null &&
          RegExp(r'^(19|20)\d{2}$').hasMatch(match.group(0)!.trim()) &&
          _endsWithMonth.hasMatch(text.substring(0, start));
      if (isYear) continue;
      if (value != null && value >= 100) {
        return (amount: value, raw: match.group(0)!);
      }
    }
    return null;
  }

  static int? _parseNumberWithSuffix(String number, String? suffix) {
    if (suffix == 'jt' || suffix == 'juta') {
      final normalized = number.replaceAll(',', '.');
      final d = double.tryParse(normalized);
      return d == null ? null : (d * 1000000).round();
    }
    if (suffix == 'rb' || suffix == 'ribu' || suffix == 'k') {
      final normalized = number.replaceAll(',', '.');
      final d = double.tryParse(normalized);
      return d == null ? null : (d * 1000).round();
    }
    final digits = number.replaceAll('.', '').replaceAll(',', '');
    return int.tryParse(digits);
  }

  static String _cleanFinanceTitle(String input, String amountRaw) {
    var result = input.replaceFirst(amountRaw, ' ');
    result = result.replaceFirst(
      RegExp(
        r'^(ceila[,\s]+)?(tolong\s+)?(catat|tambah|simpan)?\s*(keluar|pengeluaran|masuk|pemasukan|expense|income)\s*',
        caseSensitive: false,
      ),
      '',
    );
    result = result
        .replaceAll(RegExp(r'\b(rp\.?|rupiah|sebesar|buat|untuk)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (result.isEmpty) return '';
    final capitalized = result[0].toUpperCase() + result.substring(1);
    return capitalized.length > 120 ? capitalized.substring(0, 120) : capitalized;
  }

  static ({String title, DateTime? dueDate}) _extractTaskAndDueDate(
    String text,
    DateTime now,
  ) {
    var remaining = text;
    DateTime? baseDay;

    if (RegExp(r'\bhari ini\b', caseSensitive: false).hasMatch(remaining)) {
      baseDay = DateTime(now.year, now.month, now.day);
      remaining = remaining.replaceFirst(
        RegExp(r'\bhari ini\b', caseSensitive: false),
        ' ',
      );
    } else if (RegExp(r'\blusa\b', caseSensitive: false).hasMatch(remaining)) {
      baseDay = DateTime(now.year, now.month, now.day + 2);
      remaining = remaining.replaceFirst(
        RegExp(r'\blusa\b', caseSensitive: false),
        ' ',
      );
    } else if (RegExp(r'\bbesok\b', caseSensitive: false).hasMatch(remaining)) {
      baseDay = DateTime(now.year, now.month, now.day + 1);
      remaining = remaining.replaceFirst(
        RegExp(r'\bbesok\b', caseSensitive: false),
        ' ',
      );
    }

    int? hour;
    int minute = 0;
    for (final m in _timePattern.allMatches(remaining)) {
      final hasKeyword =
          m.group(0)!.toLowerCase().contains('jam') ||
          m.group(0)!.toLowerCase().contains('pukul') ||
          m.group(2) != null ||
          m.group(3) != null;
      if (!hasKeyword) continue;
      final parsedHour = int.tryParse(m.group(1) ?? '');
      final parsedMinute = int.tryParse(m.group(2) ?? '0') ?? 0;
      if (parsedHour == null || parsedHour > 23 || parsedMinute > 59) continue;
      final period = m.group(3)?.toLowerCase();
      var adjusted = parsedHour;
      if (period == 'malam' && (adjusted == 12 || adjusted <= 4)) {
        // "jam 12 malam" and "jam 1 malam" fall after midnight, so they belong
        // to the next calendar day.
        adjusted = adjusted == 12 ? 24 : adjusted + 24;
      } else if ((period == 'sore' || period == 'malam') && adjusted < 12) {
        adjusted += 12;
      } else if (period == 'siang' && adjusted >= 1 && adjusted <= 5) {
        adjusted += 12;
      }
      hour = adjusted;
      minute = parsedMinute;
      remaining = remaining.replaceFirst(m.group(0)!, ' ');
      break;
    }

    DateTime? dueDate;
    if (baseDay != null) {
      dueDate = DateTime(
        baseDay.year,
        baseDay.month,
        baseDay.day,
        hour ?? 9,
        minute,
      );
    } else if (hour != null) {
      // No day given: use the next time the clock shows this hour.
      final candidate = DateTime(
        now.year,
        now.month,
        now.day,
        hour % 24,
        minute,
      );
      dueDate = candidate.isAfter(now)
          ? candidate
          : candidate.add(const Duration(days: 1));
    }

    final clean = remaining.replaceAll(RegExp(r'\s+'), ' ').trim();
    final title = clean.isEmpty
        ? ''
        : clean[0].toUpperCase() + clean.substring(1);
    return (
      title: title.length > 120 ? title.substring(0, 120) : title,
      dueDate: dueDate,
    );
  }

  static String _guessCategory(EntryKind type, String lower) {
    if (type == EntryKind.income) {
      if (lower.contains('gaji')) return 'Gaji';
      if (lower.contains('freelance') || lower.contains('proyek')) {
        return 'Freelance';
      }
      if (lower.contains('bonus')) return 'Bonus';
      return 'Lainnya';
    }
    if (RegExp(r'kopi|makan|sarapan|nasi|\bmie\b|bakso|ayam|minum|jajan')
        .hasMatch(lower)) {
      return 'Makan';
    }
    if (RegExp(r'bensin|parkir|\btol\b|ojol|grab|gojek|kereta|tiket')
        .hasMatch(lower)) {
      return 'Transportasi';
    }
    if (RegExp(r'listrik|\bpln\b|wifi|\bair\b|pdam|pulsa|kuota|tagihan|bpjs')
        .hasMatch(lower)) {
      return 'Tagihan';
    }
    if (RegExp(r'servis|\boli\b|bengkel|\bban\b|cuci motor').hasMatch(lower)) {
      return 'Servis';
    }
    if (RegExp(r'belanja|indomaret|alfamart|tokopedia|shopee|baju')
        .hasMatch(lower)) {
      return 'Belanja';
    }
    return 'Lainnya';
  }

  static MemoryCategory _guessMemoryCategory(String lower) {
    if (RegExp(r'motor|mobil|oli|servis|km').hasMatch(lower)) {
      return MemoryCategory.vehicle;
    }
    if (RegExp(r'gaji|budget|anggaran|nabung|uang|rupiah').hasMatch(lower)) {
      return MemoryCategory.finance;
    }
    if (RegExp(r'tiap|setiap|rutin|biasanya|jam').hasMatch(lower)) {
      return MemoryCategory.habit;
    }
    if (RegExp(r'suka|lebih suka|jangan|panggil').hasMatch(lower)) {
      return MemoryCategory.preference;
    }
    return MemoryCategory.fact;
  }

  static String _slugKey(String content) {
    final words = content
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(4)
        .join('_');
    final key = words.isEmpty ? 'catatan_${DateTime.now().millisecondsSinceEpoch}' : words;
    return key.length > 60 ? key.substring(0, 60) : key;
  }

  static String helpHint() {
    return 'Ceila sedang dalam mode offline. Kamu tetap bisa pakai perintah cepat seperti:\n'
        '• "keluar 25rb kopi"\n'
        '• "masuk 500rb freelance"\n'
        '• "tugas bayar listrik besok 09:00"\n'
        '• "saldo bulan ini" / "tugas terlambat" / "jadwal servis"\n'
        '• "ingat bahwa motor utamaku Vario 160"\n\n'
        'Untuk obrolan bebas dengan AI, pasang API key gratis (misalnya Gemini) di Pengaturan > Asisten AI.';
  }

  static String formatDueNote(DateTime? dueDate) =>
      dueDate == null ? 'Tanpa tenggat' : 'Tenggat ${formatDateTime(dueDate)}';
}
