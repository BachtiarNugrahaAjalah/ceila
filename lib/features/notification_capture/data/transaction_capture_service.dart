import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../entries/domain/entities/entry_entity.dart';
import '../../entries/domain/usecases/entry_usecases.dart';

class TransactionCaptureService {
  static const _channel = MethodChannel('ceila/tx_capture');

  static bool get isPlatformSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final AddEntry _addEntry;
  final ValueNotifier<EntryEntity?> pendingDraft = ValueNotifier<EntryEntity?>(
    null,
  );
  bool _draining = false;

  TransactionCaptureService(this._addEntry);

  Future<void> start() async {
    if (!isPlatformSupported) return;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onPendingTransactions':
          await drainPending();
          return;
        case 'onDraftTransaction':
          await checkDraft();
          return;
      }
    });
    await drainPending();
    await checkDraft();
  }

  Future<bool> isNotificationAccessGranted() async {
    if (!isPlatformSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('isNotificationAccessGranted') ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> openNotificationAccessSettings() async {
    if (!isPlatformSupported) return;
    await _channel.invokeMethod<bool>('openNotificationAccessSettings');
  }

  /// Whether Android lets Ceila see which app is in front.
  Future<bool> hasUsageAccess() async {
    if (!isPlatformSupported) return false;
    return await _channel.invokeMethod<bool>('hasUsageAccess') ?? false;
  }

  Future<void> openUsageAccessSettings() async {
    if (!isPlatformSupported) return;
    await _channel.invokeMethod<bool>('openUsageAccessSettings');
  }

  /// Applies a changed setting to the reminder after a payment.
  Future<void> refreshPaymentReminder() async {
    if (!isPlatformSupported) return;
    await _channel.invokeMethod<void>('refreshPaymentReminder');
  }

  Future<void> sendTestConfirmation() async {
    if (!isPlatformSupported) return;
    await _channel.invokeMethod<bool>('sendTestConfirmation');
  }

  /// Saves the transactions queued by the notification listener.
  ///
  /// Each one leaves the native queue only after it is stored, so a failed save
  /// is retried on the next drain instead of being lost.
  Future<int> drainPending() async {
    if (!isPlatformSupported || _draining) return 0;
    _draining = true;
    try {
      final raw = await _channel.invokeMethod<String>(
        'getPendingTransactions',
      );
      if (raw == null || raw.isEmpty || raw == '[]') return 0;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return 0;
      var saved = 0;
      for (final item in decoded) {
        final entry = parseTransactionMap(item);
        try {
          if (entry != null) {
            await _addEntry(entry);
            saved++;
          }
          // Invalid items are removed too; retrying them cannot succeed.
          await _channel.invokeMethod<void>('removePendingTransaction', {
            'id': item is Map ? item['id'] : null,
          });
        } on Exception catch (error, stackTrace) {
          FlutterError.reportError(
            FlutterErrorDetails(exception: error, stack: stackTrace),
          );
        }
      }
      return saved;
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stackTrace),
      );
      return 0;
    } finally {
      _draining = false;
    }
  }

  Future<void> checkDraft() async {
    if (!isPlatformSupported) return;
    try {
      final raw = await _channel.invokeMethod<String>(
        'consumeDraftTransaction',
      );
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      // A payment reminder does not know the amount; the form asks for it.
      final entry = parseTransactionMap(decoded, requireAmount: false);
      if (entry != null) {
        pendingDraft.value = entry;
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stackTrace),
      );
    }
  }

  void clearDraft() {
    pendingDraft.value = null;
  }

  @visibleForTesting
  static EntryEntity? parseTransactionMap(
    Object? raw, {
    bool requireAmount = true,
  }) {
    if (raw is! Map) return null;
    final type = switch (raw['type']) {
      'income' => EntryKind.income,
      'expense' => EntryKind.expense,
      _ => null,
    };
    final title = raw['title'];
    final amountRaw = raw['amount'];
    final amount = amountRaw is int
        ? amountRaw
        : (amountRaw is num ? amountRaw.toInt() : null);
    if (type == null ||
        title is! String ||
        title.trim().isEmpty ||
        (amount == null ? requireAmount : amount <= 0)) {
      return null;
    }
    final createdMs = raw['createdAt'];
    final createdAt = createdMs is int
        ? DateTime.fromMillisecondsSinceEpoch(createdMs)
        : DateTime.now();
    final category = raw['category'];
    final note = raw['note'];

    return EntryEntity(
      type: type,
      title: title.trim().length > 120
          ? title.trim().substring(0, 120)
          : title.trim(),
      note: note is String && note.trim().isNotEmpty ? note.trim() : null,
      createdAt: createdAt,
      amount: amount,
      category: category is String && category.trim().isNotEmpty
          ? category.trim()
          : null,
    );
  }
}
