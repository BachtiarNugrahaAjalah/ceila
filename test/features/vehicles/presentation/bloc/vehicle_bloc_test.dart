import 'dart:async';

import 'package:ceila/features/vehicles/domain/entities/vehicle_entity.dart';
import 'package:ceila/features/vehicles/domain/repositories/vehicles_repository.dart';
import 'package:ceila/features/vehicles/presentation/bloc/vehicle_bloc.dart';
import 'package:ceila/features/vehicles/presentation/bloc/vehicle_event_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockVehiclesRepository extends Mock implements VehiclesRepository {}

void main() {
  late _MockVehiclesRepository repository;
  late StreamController<List<VehicleEntity>> controller;
  late VehicleBloc bloc;

  const vehicles = [
    VehicleEntity(id: 1, name: 'Kendaraan saya', currentKm: 12000, isDefault: false),
    VehicleEntity(id: 2, name: 'Motor', currentKm: 5400, isDefault: true),
  ];

  setUp(() {
    repository = _MockVehiclesRepository();
    controller = StreamController<List<VehicleEntity>>.broadcast();
    when(() => repository.watchVehicles()).thenAnswer((_) => controller.stream);
    when(() => repository.addVehicle(any())).thenAnswer((_) async {});
    when(() => repository.updateKm(any(), any())).thenAnswer((_) async {});
    when(() => repository.deleteVehicle(any())).thenAnswer((_) async {});
    when(() => repository.setDefault(any())).thenAnswer((_) async {});

    bloc = VehicleBloc(repository);
  });

  tearDown(() async {
    await bloc.close();
    await controller.close();
  });

  test('loads vehicles and tracks the default vehicle id', () async {
    bloc.add(const VehiclesStarted());
    await Future<void>.delayed(Duration.zero); // let the bloc subscribe
    controller.add(vehicles);
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.loading, isFalse);
    expect(bloc.state.error, isNull);
    expect(bloc.state.vehicles, vehicles);
    expect(bloc.state.selectedId, 2);
  });

  test('emits error state when vehicle stream fails', () async {
    bloc.add(const VehiclesStarted());
    await Future<void>.delayed(Duration.zero); // let the bloc subscribe
    controller.addError(Exception('db error'));
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.loading, isFalse);
    expect(bloc.state.error, isNotNull);
  });

  test('delegates add, updateKm, setDefault, and delete to repository', () async {
    bloc.add(const VehicleAddRequested('Mobil'));
    bloc.add(const VehicleUpdateKmRequested(2, 6000));
    bloc.add(const VehicleSetDefaultRequested(1));
    bloc.add(const VehicleDeleteRequested(2));
    await Future<void>.delayed(Duration.zero);

    verify(() => repository.addVehicle('Mobil')).called(1);
    verify(() => repository.updateKm(2, 6000)).called(1);
    verify(() => repository.setDefault(1)).called(1);
    verify(() => repository.deleteVehicle(2)).called(1);
  });
}
