import 'dart:async';

import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:ceila/features/overlay/data/quick_add_store.dart';
import 'package:ceila/features/overlay/presentation/overlay_entrypoint.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeStore implements QuickAddStore {
  final added = <EntryEntity>[];
  final completed = <int>[];
  bool failing = false;
  bool closed = false;
  List<EntryEntity> tasks = [
    EntryEntity(
      id: 7,
      type: EntryKind.task,
      title: 'Bayar listrik',
      createdAt: DateTime(2026),
      dueDate: DateTime(2026),
    ),
  ];

  @override
  Future<void> add(EntryEntity entry) async {
    if (failing) throw StateError('db');
    added.add(entry);
  }

  @override
  Future<void> complete(int id) async {
    completed.add(id);
    tasks = [
      for (final t in tasks)
        if (t.id != id) t,
    ];
  }

  @override
  Future<List<EntryEntity>> openTasks() async => tasks;

  @override
  Future<void> close() async => closed = true;
}

void main() {
  const channel = MethodChannel('ceila/bubble_panel');
  late _FakeStore store;
  late List<String> nativeCalls;

  Future<void> fromNative(
    WidgetTester tester,
    String method, [
    String? argument,
  ]) async {
    // Not awaited: closing finishes only after the frames pumped below.
    unawaited(
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, argument)),
        (_) {},
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {double keyboard = 0}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
    addTearDown(tester.view.reset);
    store = _FakeStore();
    nativeCalls = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      nativeCalls.add(call.method);
      return null;
    });
    await tester.pumpWidget(QuickAddOverlayApp(openStore: () => store));
    await fromNative(tester, 'open');
  }

  testWidgets('saves an expense and closes by itself', (tester) async {
    await open(tester);
    await tester.tap(find.text('Keluar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Judul'), 'Kopi');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nominal (Rp)'),
      '25000',
    );
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(store.added.single.title, 'Kopi');
    expect(store.added.single.amount, 25000);
    expect(nativeCalls, ['close']);
    expect(store.closed, isTrue);
  });

  testWidgets('keeps the text and says so when saving fails', (tester) async {
    await open(tester);
    store.failing = true;
    await tester.enterText(find.widgetWithText(TextFormField, 'Judul'), 'Kopi');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(tester.takeException(), isStateError);
    expect(find.text('Catatan gagal disimpan. Coba lagi.'), findsOneWidget);
    expect(find.text('Kopi'), findsOneWidget);
    expect(nativeCalls, isEmpty);
  });

  testWidgets('the save button stays above the keyboard', (tester) async {
    await open(tester, keyboard: 320);
    final button = tester.getRect(find.text('Simpan'));
    expect(button.bottom, lessThan(800 - 320));
    expect(find.text('Simpan').hitTestable(), findsOneWidget);
  });

  testWidgets('keeps an unfinished note after closing with back', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Judul'), 'Kopi');
    await fromNative(tester, 'back');
    expect(nativeCalls, ['close']);

    await fromNative(tester, 'open');
    expect(find.text('Kopi'), findsOneWidget);
  });

  testWidgets('completes a task from the list', (tester) async {
    await open(tester);
    await tester.tap(find.text('Tugas (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Terlambat'), findsOneWidget);

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(store.completed, [7]);
    expect(find.text('Bayar listrik'), findsNothing);
  });

  testWidgets('a payment reminder only leaves the amount to fill in', (
    tester,
  ) async {
    await open(tester);
    await fromNative(tester, 'back');
    await fromNative(tester, 'open', 'Pembayaran DANA');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nominal (Rp)'),
      '25000',
    );
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(store.added.single.type, EntryKind.expense);
    expect(store.added.single.title, 'Pembayaran DANA');
    expect(store.added.single.amount, 25000);
  });

  testWidgets('a payment reminder keeps an unfinished note', (tester) async {
    await open(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Judul'), 'Servis');
    await fromNative(tester, 'back');
    await fromNative(tester, 'open', 'Pembayaran DANA');
    expect(find.text('Servis'), findsWidgets);
    expect(find.text('Pembayaran DANA'), findsNothing);
  });

  testWidgets('an unused payment is gone on the next normal open', (
    tester,
  ) async {
    await open(tester);
    await fromNative(tester, 'back');
    await fromNative(tester, 'open', 'Pembayaran DANA');
    expect(find.text('Pembayaran DANA'), findsOneWidget);
    await fromNative(tester, 'back');
    await fromNative(tester, 'open');
    expect(find.text('Pembayaran DANA'), findsNothing);
  });
}
