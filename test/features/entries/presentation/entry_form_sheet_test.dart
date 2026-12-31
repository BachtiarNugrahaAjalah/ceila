import 'package:ceila/core/theme/app_theme.dart';
import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:ceila/features/entries/presentation/bloc/entries_bloc.dart';
import 'package:ceila/features/entries/presentation/bloc/entries_event_state.dart';
import 'package:ceila/features/entries/presentation/widgets/entry_form_sheet.dart';
import 'package:ceila/features/vehicles/presentation/bloc/vehicle_bloc.dart';
import 'package:ceila/features/vehicles/presentation/bloc/vehicle_event_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockEntries extends Mock implements EntriesBloc {}

class _MockVehicles extends Mock implements VehicleBloc {}

void main() {
  setUpAll(() => registerFallbackValue(const EntriesQueryChanged('')));

  testWidgets('saving a captured draft keeps its capture time', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final entries = _MockEntries();
    when(() => entries.state).thenReturn(const EntriesState());
    when(() => entries.stream).thenAnswer((_) => const Stream.empty());
    final vehicles = _MockVehicles();
    when(() => vehicles.state).thenReturn(const VehicleState());
    when(() => vehicles.stream).thenAnswer((_) => const Stream.empty());
    final capturedAt = DateTime(2026, 11, 10, 8, 30);

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<EntriesBloc>.value(value: entries),
          BlocProvider<VehicleBloc>.value(value: vehicles),
        ],
        child: MaterialApp(
          theme: CeilaTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showEntryForm(
                  context,
                  prefill: EntryEntity(
                    type: EntryKind.expense,
                    title: 'Kopi',
                    createdAt: capturedAt,
                    amount: 25000,
                  ),
                ),
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    final save = find.text('Simpan catatan');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final event = verify(() => entries.add(captureAny())).captured.single;
    expect((event as EntryAdded).entry.createdAt, capturedAt);
  });
}
