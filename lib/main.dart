import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/di/injection.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'features/app_lock/presentation/app_lock_controller.dart';
import 'features/app_lock/presentation/app_lock_gate.dart';
import 'features/assistant/presentation/bloc/assistant_bloc.dart';
import 'features/assistant/presentation/bloc/assistant_event_state.dart';
import 'features/entries/presentation/bloc/entries_bloc.dart';
import 'features/entries/presentation/bloc/entries_event_state.dart';
import 'features/finance/presentation/bloc/finance_bloc.dart';
import 'features/finance/presentation/bloc/finance_event_state.dart';
import 'features/home/presentation/pages/home_shell_page.dart';
import 'features/notification_capture/data/transaction_capture_service.dart';
import 'features/overlay/data/overlay_service.dart';
import 'features/overlay/presentation/overlay_entrypoint.dart';
import 'features/reminders/data/reminder_service.dart';
import 'features/vehicles/presentation/bloc/vehicle_bloc.dart';
import 'features/vehicles/presentation/bloc/vehicle_event_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initDependencies();
  await sl<ThemeController>().init();
  await sl<AppLockController>().init();
  runApp(const CeilaApp());
  if (ReminderService.isPlatformSupported) {
    unawaited(sl<ReminderService>().start());
  }
  if (OverlayService.isPlatformSupported) {
    unawaited(sl<OverlayService>().start());
  }
  if (TransactionCaptureService.isPlatformSupported) {
    unawaited(sl<TransactionCaptureService>().start());
  }
}

@pragma('vm:entry-point')
void overlayMain() {
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: CeilaTheme.light(),
      darkTheme: CeilaTheme.dark(),
      home: const QuickAddOverlay(),
    ),
  );
}

class CeilaApp extends StatelessWidget {
  const CeilaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) => sl<EntriesBloc>()..add(const EntriesStarted()),
        ),
        BlocProvider(
          create: (_) => sl<VehicleBloc>()..add(const VehiclesStarted()),
        ),
        BlocProvider(
          create: (_) =>
              sl<FinanceSummaryBloc>()..add(const FinanceSummaryStarted()),
        ),
        BlocProvider(
          create: (_) => sl<AssistantBloc>()..add(const AssistantStarted()),
        ),
      ],
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: sl<ThemeController>(),
        builder: (context, themeMode, _) => MaterialApp(
          title: 'Ceila',
          debugShowCheckedModeBanner: false,
          theme: CeilaTheme.light(),
          darkTheme: CeilaTheme.dark(),
          themeMode: themeMode,
          builder: (context, child) => AppLockGate(
            controller: sl<AppLockController>(),
            child: child ?? const SizedBox.shrink(),
          ),
          home: const HomeShellPage(),
        ),
      ),
    );
  }
}
