import 'package:flutter/material.dart';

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
    final message = controller.message;
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 56,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text('Ceila terkunci', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(
                  message ?? 'Verifikasi dengan biometrik atau PIN perangkat.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 24),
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
