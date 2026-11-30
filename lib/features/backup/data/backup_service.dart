import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/database/app_database.dart';

/// A backup file that cannot be restored. [message] is shown to the user.
class BackupFormatException implements Exception {
  final String message;
  const BackupFormatException(this.message);

  @override
  String toString() => 'BackupFormatException: $message';
}

class RestoreResult {
  final int entries;
  final int vehicles;
  const RestoreResult({required this.entries, required this.vehicles});
}

class BackupService {
  static const currentVersion = 1;

  final AppDatabase db;
  BackupService(this.db);

  Future<Map<String, dynamic>> buildBackup() async {
    final entries = await db.select(db.entries).get();
    final vehicles = await db.select(db.vehicles).get();
    return {
      'version': currentVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'vehicles': vehicles.map((v) => v.toJson()).toList(),
      'entries': entries.map((e) => e.toJson()).toList(),
    };
  }

  Future<String> exportJson() async {
    final payload = await buildBackup();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/ceila-backup.json');
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
    );
    await Share.shareXFiles([XFile(file.path)], text: 'Cadangan Ceila');
    return file.path;
  }

  /// Asks the user for a backup file and restores it.
  /// Returns `null` when no file was picked.
  Future<RestoreResult?> restoreJson() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    return restoreFromJson(await File(path).readAsString());
  }

  /// Replaces all entries, and the vehicles when the backup has any, with the
  /// backup's contents. Ids are kept so entries still point at their vehicle.
  ///
  /// The whole file is checked before anything is written; a bad file throws
  /// [BackupFormatException] and leaves the data untouched.
  Future<RestoreResult> restoreFromJson(String json) async {
    final (:vehicles, :entries) = _parse(json);

    await db.transaction(() async {
      await db.delete(db.entries).go();
      if (vehicles.isNotEmpty) {
        await db.delete(db.vehicles).go();
        await db.batch((b) => b.insertAll(db.vehicles, vehicles));
      }
      final vehicleIds = await _ensureOneDefaultVehicle();
      await db.batch(
        (b) => b.insertAll(db.entries, [
          for (final entry in entries)
            // A vehicle that no longer exists would break the foreign key.
            entry.vehicleId == null || vehicleIds.contains(entry.vehicleId)
                ? entry
                : entry.copyWith(vehicleId: const Value(null)),
        ]),
      );
    });

    return RestoreResult(entries: entries.length, vehicles: vehicles.length);
  }

  /// Makes sure exactly one vehicle is the default, since new maintenance
  /// entries are assigned to it. Returns the ids of all vehicles.
  Future<Set<int>> _ensureOneDefaultVehicle() async {
    var vehicles = await (db.select(
      db.vehicles,
    )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    if (vehicles.isEmpty) {
      await db
          .into(db.vehicles)
          .insert(
            VehiclesCompanion.insert(
              name: 'Kendaraan saya',
              isDefault: const Value(true),
            ),
          );
      vehicles = await db.select(db.vehicles).get();
    }
    final defaultId = vehicles
        .firstWhere((v) => v.isDefault, orElse: () => vehicles.first)
        .id;
    await db
        .update(db.vehicles)
        .write(const VehiclesCompanion(isDefault: Value(false)));
    await (db.update(db.vehicles)..where((t) => t.id.equals(defaultId))).write(
      const VehiclesCompanion(isDefault: Value(true)),
    );
    return vehicles.map((v) => v.id).toSet();
  }

  static ({List<Vehicle> vehicles, List<Entry> entries}) _parse(String json) {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const BackupFormatException(
        'File bukan cadangan Ceila yang valid.',
      );
    }
    if (decoded is! Map ||
        decoded['entries'] is! List ||
        (decoded['vehicles'] != null && decoded['vehicles'] is! List)) {
      throw const BackupFormatException(
        'File bukan cadangan Ceila yang valid.',
      );
    }
    final version = decoded['version'];
    if (version is! int || version < 1 || version > currentVersion) {
      throw const BackupFormatException(
        'Versi cadangan tidak didukung. Perbarui Ceila lalu coba lagi.',
      );
    }

    try {
      return (
        vehicles: [
          for (final raw in (decoded['vehicles'] as List?) ?? const [])
            Vehicle.fromJson(Map<String, dynamic>.from(raw as Map)),
        ],
        entries: [
          for (final raw in decoded['entries'] as List)
            Entry.fromJson(Map<String, dynamic>.from(raw as Map)),
        ],
      );
    } on Object {
      // Missing fields, wrong types, or unknown entry types.
      throw const BackupFormatException(
        'Isi cadangan rusak atau tidak lengkap.',
      );
    }
  }
}
