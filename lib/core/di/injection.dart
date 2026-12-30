import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';

import '../../core/database/app_database.dart';
import '../../core/security/screen_privacy.dart';
import '../../core/security/secure_key_store.dart';
import '../../core/theme/theme_controller.dart';
import '../../features/app_lock/data/device_authenticator.dart';
import '../../features/app_lock/presentation/app_lock_controller.dart';
import '../../features/assistant/data/assistant_orchestrator.dart';
import '../../features/assistant/data/assistant_settings_repository.dart';
import '../../features/assistant/data/ceila_tool_registry.dart';
import '../../features/assistant/data/llm_provider.dart';
import '../../features/assistant/presentation/bloc/assistant_bloc.dart';
import '../../features/backup/data/backup_service.dart';
import '../../features/entries/data/datasources/entries_local_datasource.dart';
import '../../features/entries/data/repositories/entries_repository_impl.dart';
import '../../features/entries/domain/repositories/entries_repository.dart';
import '../../features/entries/domain/usecases/entry_usecases.dart';
import '../../features/entries/presentation/bloc/entries_bloc.dart';
import '../../features/finance/presentation/bloc/finance_bloc.dart';
import '../../features/notification_capture/data/transaction_capture_service.dart';
import '../../features/overlay/data/overlay_service.dart';
import '../../features/reminders/data/reminder_service.dart';
import '../../features/settings/data/settings_repository.dart';
import '../../features/vehicles/data/repositories/vehicles_repository_impl.dart';
import '../../features/vehicles/domain/repositories/vehicles_repository.dart';
import '../../features/vehicles/presentation/bloc/vehicle_bloc.dart';

final sl = GetIt.instance;

Future<void> initDependencies() async {
  sl.registerLazySingleton<AppDatabase>(() => AppDatabase());
  sl.registerLazySingleton<EntriesLocalDataSource>(
    () => EntriesLocalDataSource(sl()),
  );
  sl.registerLazySingleton<EntriesRepository>(
    () => EntriesRepositoryImpl(sl()),
  );
  sl.registerLazySingleton(() => WatchEntries(sl()));
  sl.registerLazySingleton(() => AddEntry(sl()));
  sl.registerLazySingleton(() => UpdateEntry(sl()));
  sl.registerLazySingleton(() => DeleteEntry(sl()));
  sl.registerLazySingleton(() => SetTaskDone(sl()));
  sl.registerLazySingleton<SecureKeyStore>(() => AndroidSecureKeyStore());
  sl.registerLazySingleton(() => SettingsRepository());
  sl.registerLazySingleton(() => AssistantSettingsRepository(sl()));
  sl.registerLazySingleton<LlmProvider>(() => HttpLlmProvider());
  sl.registerLazySingleton(() => ThemeController(sl()));
  sl.registerLazySingleton(() => BackupService(sl()));
  sl.registerLazySingleton(
    () => AppLockController(
      sl(),
      DeviceAuthenticator(),
      supported: !kIsWeb,
      setScreenSecure: setScreenSecure,
    ),
  );
  sl.registerLazySingleton(() => ReminderService(sl(), sl()));
  sl.registerLazySingleton(() => TransactionCaptureService(sl()));
  sl.registerLazySingleton(() => OverlayService(sl(), sl(), sl(), sl(), sl()));
  sl.registerLazySingleton<VehiclesRepository>(
    () => VehiclesRepositoryImpl(sl()),
  );
  sl.registerLazySingleton(() => CeilaToolRegistry(sl(), sl(), sl(), sl()));
  sl.registerLazySingleton(
    () => AssistantOrchestrator(sl(), sl(), sl(), sl()),
  );
  sl.registerFactory(() => VehicleBloc(sl<VehiclesRepository>(), sl()));
  sl.registerFactory(() => FinanceSummaryBloc(sl<EntriesRepository>()));
  sl.registerFactory(() => EntriesBloc(sl(), sl(), sl(), sl(), sl(), sl()));
  sl.registerFactory(() => AssistantBloc(sl(), sl(), sl()));
}
