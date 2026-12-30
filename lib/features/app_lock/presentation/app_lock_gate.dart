import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import 'app_lock_controller.dart';

/// Covers the whole app with a lock screen while [controller] is locked.
///
/// Place it in `MaterialApp.builder` so it sits above every route.
class AppLockGate extends StatefulWidget {
  final AppLockController controller;
  final Widget child;

  const AppLockGate({super.key, required this.controller, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.promptIfNeeded();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        widget.controller.onAppHidden();
      case AppLifecycleState.resumed:
        widget.controller.promptIfNeeded();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final locked = widget.controller.isLocked;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(
              excluding: locked,
              child: IgnorePointer(ignoring: locked, child: widget.child),
            ),
            if (locked) _LockScreen(controller: widget.controller),
          ],
        );
      },
    );
  }
}

class _LockScreen extends StatelessWidget {
  final AppLockController controller;

  const _LockScreen({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = CeilaColors.of(context);
    final message = controller.message;
    return Material(
      color: colors.canvas,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CeilaIconBadge(
                  icon: Icons.lock_outline,
                  tone: colors.task,
                  size: 72,
                  iconSize: 34,
                ),
                const SizedBox(height: 20),
                Text('Ceila terkunci', style: theme.textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text(
                  message ?? 'Verifikasi dengan biometrik atau PIN perangkat.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 28),
                FilledButton.icon(
                  onPressed: controller.isAuthenticating
                      ? null
                      : controller.unlock,
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('Buka kunci'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
