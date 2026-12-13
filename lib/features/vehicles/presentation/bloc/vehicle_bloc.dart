import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../settings/data/settings_repository.dart';
import '../../domain/entities/vehicle_entity.dart';
import '../../domain/repositories/vehicles_repository.dart';
import 'vehicle_event_state.dart';

class VehicleBloc extends Bloc<VehicleEvent, VehicleState> {
  final VehiclesRepository _repository;
  final SettingsRepository? _settings;
  StreamSubscription<List<VehicleEntity>>? _sub;

  VehicleBloc(this._repository, [this._settings])
    : super(const VehicleState()) {
    on<VehiclesStarted>(_onStarted);
    on<VehicleAddRequested>(_onAdd);
    on<VehicleUpdateKmRequested>(_onUpdateKm);
    on<VehicleDeleteRequested>(_onDelete);
    on<VehicleSetDefaultRequested>(_onSetDefault);
    on<VehiclesLoaded>(_onLoaded);
    on<VehiclesLoadFailed>(_onLoadFailed);
  }

  Future<void> _onStarted(
    VehiclesStarted event,
    Emitter<VehicleState> emit,
  ) async {
    emit(state.copyWith(loading: true, clearError: true));
    await _sub?.cancel();
    _sub = _repository.watchVehicles().listen(
      (items) => add(VehiclesLoaded(items)),
      onError: (Object error, StackTrace stackTrace) {
        addError(error, stackTrace);
        add(const VehiclesLoadFailed());
      },
    );
  }

  void _onLoaded(VehiclesLoaded event, Emitter<VehicleState> emit) {
    int? defaultId;
    for (final v in event.vehicles) {
      if (v.isDefault) {
        defaultId = v.id;
        break;
      }
    }
    emit(
      state.copyWith(
        vehicles: event.vehicles,
        selectedId: defaultId,
        loading: false,
        clearError: true,
      ),
    );
  }

  void _onLoadFailed(VehiclesLoadFailed event, Emitter<VehicleState> emit) {
    emit(
      state.copyWith(
        loading: false,
        error: 'Data kendaraan tidak dapat dimuat. Coba lagi.',
      ),
    );
  }

  Future<void> _onAdd(
    VehicleAddRequested event,
    Emitter<VehicleState> emit,
  ) async {
    try {
      await _repository.addVehicle(event.name);
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
    }
  }

  Future<void> _onUpdateKm(
    VehicleUpdateKmRequested event,
    Emitter<VehicleState> emit,
  ) async {
    try {
      await _repository.updateKm(event.vehicleId, event.newKm);
      await _settings?.setLastKmUpdatedAt(DateTime.now());
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
    }
  }

  Future<void> _onDelete(
    VehicleDeleteRequested event,
    Emitter<VehicleState> emit,
  ) async {
    try {
      await _repository.deleteVehicle(event.vehicleId);
    } on Object catch (error, stackTrace) {
      // The page only offers deleting non-default vehicles; report anything
      // unexpected instead of crashing the event handler.
      addError(error, stackTrace);
    }
  }

  Future<void> _onSetDefault(
    VehicleSetDefaultRequested event,
    Emitter<VehicleState> emit,
  ) async {
    try {
      await _repository.setDefault(event.vehicleId);
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
