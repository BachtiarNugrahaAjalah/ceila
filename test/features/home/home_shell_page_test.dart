import 'package:ceila/core/di/injection.dart';
import 'package:ceila/core/theme/app_theme.dart';
import 'package:ceila/features/assistant/presentation/bloc/assistant_bloc.dart';
import 'package:ceila/features/assistant/presentation/bloc/assistant_event_state.dart';
import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:ceila/features/entries/presentation/bloc/entries_bloc.dart';
import 'package:ceila/features/entries/presentation/bloc/entries_event_state.dart';
import 'package:ceila/features/finance/presentation/bloc/finance_bloc.dart';
import 'package:ceila/features/finance/presentation/bloc/finance_event_state.dart';
import 'package:ceila/features/home/presentation/pages/home_shell_page.dart';
import 'package:ceila/features/notification_capture/data/transaction_capture_service.dart';
import 'package:ceila/features/settings/data/settings_repository.dart';
import 'package:ceila/features/vehicles/domain/entities/vehicle_entity.dart';
import 'package:ceila/features/vehicles/presentation/bloc/vehicle_bloc.dart';
import 'package:ceila/features/vehicles/presentation/bloc/vehicle_event_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockEntries extends Mock implements EntriesBloc {}

class _MockVehicles extends Mock implements VehicleBloc {}

class _MockFinance extends Mock implements FinanceSummaryBloc {}

class _MockAssistant extends Mock implements AssistantBloc {}

class _MockCapture extends Mock implements TransactionCaptureService {}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final capture = _MockCapture();
    when(() => capture.pendingDraft).thenReturn(ValueNotifier(null));
    sl.registerSingleton<TransactionCaptureService>(capture);
    sl.registerSingleton<SettingsRepository>(SettingsRepository());
  });

  tearDown(() => sl.reset());

  T stub<S, T extends BlocBase<S>>(T bloc, S state) {
    when(() => bloc.state).thenReturn(state);
    when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
    return bloc;
  }

  Future<void> pumpShell(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<EntriesBloc>.value(
            value: stub(
              _MockEntries(),
              EntriesState(
                loading: false,
                entries: [
                  EntryEntity(
                    id: 1,
                    type: EntryKind.task,
                    title: 'Bayar listrik',
                    createdAt: now,
                    dueDate: now.subtract(const Duration(days: 2)),
                  ),
                  EntryEntity(
                    id: 2,
                    type: EntryKind.maintenance,
                    title: 'Ganti oli',
                    createdAt: now,
                    vehicleId: 1,
                    nextKm: 12300,
                  ),
                  EntryEntity(
                    id: 3,
                    type: EntryKind.expense,
                    title: 'Kopi',
                    createdAt: now,
                    amount: 25000,
                  ),
                ],
              ),
            ),
          ),
          BlocProvider<VehicleBloc>.value(
            value: stub(
              _MockVehicles(),
              const VehicleState(
                loading: false,
                vehicles: [
                  VehicleEntity(
                    id: 1,
                    name: 'Vario 160',
                    currentKm: 12000,
                    isDefault: true,
                  ),
                ],
              ),
            ),
          ),
          BlocProvider<FinanceSummaryBloc>.value(
            value: stub(
              _MockFinance(),
              const FinanceSummaryState(
                loading: false,
                period: FinancePeriod.today,
                totalExpense: 25000,
                balance: -25000,
                monthBalance: 1250000,
              ),
            ),
          ),
          BlocProvider<AssistantBloc>.value(
            value: stub(_MockAssistant(), const AssistantState(loading: false)),
          ),
        ],
        child: MaterialApp(
          theme: CeilaTheme.light(),
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: child!,
          ),
          home: const HomeShellPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('opens on the month balance and what needs attention', (
    tester,
  ) async {
    await pumpShell(tester);

    expect(find.bySemanticsLabel('Rp 1.250.000'), findsOneWidget);
    expect(find.text('Perlu perhatian'), findsOneWidget);
    expect(find.text('Terlambat'), findsOneWidget);
    expect(find.text('300 km lagi'), findsOneWidget);
    expect(find.text('Hari ini'), findsWidgets);
  });

  testWidgets('back returns to the notes tab', (tester) async {
    await pumpShell(tester);
    int selected() =>
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

    await tester.tap(find.text('Uang'));
    await tester.pumpAndSettle();
    expect(selected(), 1);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(selected(), 0);
  });

  testWidgets('opens another screen from a tab that has an add button', (
    tester,
  ) async {
    await pumpShell(tester);
    Navigator.of(tester.element(find.byType(HomeShellPage)))
        .push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits with large text on every tab', (tester) async {
    await pumpShell(tester, textScale: 1.6);
    for (final tab in ['Uang', 'Kendaraan', 'Asisten', 'Catatan']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tab),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
  });
}
