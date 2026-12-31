import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_theme.dart';
import '../../settings/data/settings_repository.dart';
import '../data/quick_add_store.dart';
import 'quick_add_panel.dart';

/// Root of the panel that the floating icon opens.
///
/// Android calls `open` when it has put the panel's window on screen, with a
/// title if it is about a payment that was just made, and `back` for a back press; this calls `close` once the panel has slid away.
class QuickAddOverlayApp extends StatefulWidget {
  final QuickAddStore Function() openStore;

  const QuickAddOverlayApp({
    super.key,
    this.openStore = DatabaseQuickAddStore.open,
  });

  @override
  State<QuickAddOverlayApp> createState() => _QuickAddOverlayAppState();
}

class _QuickAddOverlayAppState extends State<QuickAddOverlayApp>
    with SingleTickerProviderStateMixin {
  static const _channel = MethodChannel('ceila/bubble_panel');

  final _navigator = GlobalKey<NavigatorState>();
  final _panel = GlobalKey<QuickAddPanelState>();
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 160),
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _slide,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  ThemeMode _themeMode = ThemeMode.system;
  QuickAddStore? _store;

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler(_onNativeCall);
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _slide.dispose();
    super.dispose();
  }

  bool get _isOpen => _store != null;

  Future<void> _onNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'open':
        await _open(call.arguments as String?);
      case 'back':
        // A date picker closes first.
        if (await _navigator.currentState?.maybePop() != true) await _close();
    }
  }

  Future<void> _open(String? paymentTitle) async {
    if (_isOpen) return;
    setState(() => _store = widget.openStore());
    unawaited(_loadTheme());
    if (MediaQueryData.fromView(View.of(context)).disableAnimations) {
      _slide.value = 1;
    } else {
      unawaited(_slide.forward());
    }
    // The panel gets its store in the next build.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _panel.currentState
        ?..startPayment(paymentTitle)
        ..refresh(),
    );
  }

  Future<void> _loadTheme() async {
    // The app may have changed it since this isolate last read it.
    await (await SharedPreferences.getInstance()).reload();
    final mode = await SettingsRepository().getThemeMode();
    if (mounted && mode != _themeMode) setState(() => _themeMode = mode);
  }

  Future<void> _close() async {
    final store = _store;
    if (store == null) return;
    setState(() => _store = null);
    FocusManager.instance.primaryFocus?.unfocus();
    if (MediaQueryData.fromView(View.of(context)).disableAnimations) {
      _slide.value = 0;
    } else {
      await _slide.reverse();
    }
    // A quick reopen keeps the window that is already there.
    if (!_isOpen) await _channel.invokeMethod<void>('close');
    await store.close();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigator,
      theme: CeilaTheme.light(),
      darkTheme: CeilaTheme.dark(),
      themeMode: _themeMode,
      color: Colors.transparent,
      home: IgnorePointer(
        ignoring: !_isOpen,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FadeTransition(
              opacity: _curve,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _close,
                child: const ColoredBox(color: Color(0x80140A28)),
              ),
            ),
            SlideTransition(
              position: Tween(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(_curve),
              child: QuickAddPanel(key: _panel, store: _store, onClose: _close),
            ),
          ],
        ),
      ),
    );
  }
}
