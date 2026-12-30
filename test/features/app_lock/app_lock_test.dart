import 'dart:async';

import 'package:ceila/features/app_lock/data/device_authenticator.dart';
import 'package:ceila/features/app_lock/presentation/app_lock_controller.dart';
import 'package:ceila/features/app_lock/presentation/app_lock_gate.dart';
import 'package:ceila/features/settings/data/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthenticator implements Authenticator {
  final results = <Future<AuthResult>>[];
  int calls = 0;

  void willSucceed() => results.add(Future.value(const AuthResult.success()));
  void willFail([String message = 'gagal']) =>
      results.add(Future.value(AuthResult.failure(message)));

  @override
  Future<AuthResult> authenticate(String reason) {
    calls++;
    return results.isEmpty
        ? Future.value(const AuthResult.failure('tidak ada hasil'))
        : results.removeAt(0);
  }
}

void main() {
  late _FakeAuthenticator auth;
  late SettingsRepository settings;

  Future<AppLockController> createController({required bool enabled}) async {
    SharedPreferences.setMockInitialValues({'app_lock_enabled': enabled});
    final controller = AppLockController(settings, auth);
    await controller.init();
    return controller;
  }

  setUp(() {
    auth = _FakeAuthenticator();
    settings = SettingsRepository();
  });

  group('AppLockController', () {
    test('stays unlocked when the lock is off', () async {
      final controller = await createController(enabled: false);

      controller.onAppHidden();
      await controller.promptIfNeeded();

      expect(controller.isLocked, isFalse);
      expect(auth.calls, 0);
    });

    test('starts locked when the lock is on, and unlocks on success', () async {
      final controller = await createController(enabled: true);
      expect(controller.isLocked, isTrue);

      auth.willSucceed();
      await controller.promptIfNeeded();

      expect(controller.isLocked, isFalse);
      expect(controller.message, isNull);
    });

    test('never locks on an unsupported platform', () async {
      SharedPreferences.setMockInitialValues({'app_lock_enabled': true});
      final controller = AppLockController(settings, auth, supported: false);
      await controller.init();

      expect(controller.isEnabled, isFalse);
      expect(controller.isLocked, isFalse);
    });

    test('stays locked after a failed attempt and prompts only once', () async {
      final controller = await createController(enabled: true);

      auth.willFail('Verifikasi dibatalkan.');
      await controller.promptIfNeeded();
      expect(controller.isLocked, isTrue);
      expect(controller.message, 'Verifikasi dibatalkan.');

      // Returning to the app must not reopen a prompt the user just cancelled.
      await controller.promptIfNeeded();
      expect(auth.calls, 1);

      auth.willSucceed();
      await controller.unlock();
      expect(controller.isLocked, isFalse);
    });

    test('locks again when the app goes to the background', () async {
      final controller = await createController(enabled: true);
      auth.willSucceed();
      await controller.promptIfNeeded();

      controller.onAppHidden();

      expect(controller.isLocked, isTrue);
      auth.willSucceed();
      await controller.promptIfNeeded();
      expect(controller.isLocked, isFalse);
    });

    test('does not lock while the system auth screen is open', () async {
      final controller = await createController(enabled: false);
      final pending = Completer<AuthResult>();
      auth.results.add(pending.future);

      final toggle = controller.setEnabled(true);
      // The system PIN screen hides the app while verifying.
      controller.onAppHidden();
      pending.complete(const AuthResult.success());

      expect(await toggle, isNull);
      expect(controller.isEnabled, isTrue);
      expect(controller.isLocked, isFalse);
    });

    test('changing the setting requires verification', () async {
      final controller = await createController(enabled: false);

      auth.willFail('Verifikasi dibatalkan.');
      expect(await controller.setEnabled(true), 'Verifikasi dibatalkan.');
      expect(controller.isEnabled, isFalse);
      expect(await settings.getAppLockEnabled(), isFalse);

      auth.willSucceed();
      expect(await controller.setEnabled(true), isNull);
      expect(controller.isEnabled, isTrue);
      expect(await settings.getAppLockEnabled(), isTrue);
    });

    test('does not lock during runWithoutLocking, then resumes locking', () async {
      final controller = await createController(enabled: true);
      auth.willSucceed();
      await controller.promptIfNeeded();
      expect(controller.isLocked, isFalse);

      await controller.runWithoutLocking(() async {
        controller.onAppHidden();
        expect(controller.isLocked, isFalse);
      });

      controller.onAppHidden();
      expect(controller.isLocked, isTrue);
    });

    test('resumes locking even if runWithoutLocking throws', () async {
      final controller = await createController(enabled: true);
      auth.willSucceed();
      await controller.promptIfNeeded();

      await expectLater(
        controller.runWithoutLocking<void>(() async {
          controller.onAppHidden();
          expect(controller.isLocked, isFalse);
          throw StateError('picker failed');
        }),
        throwsStateError,
      );

      controller.onAppHidden();
      expect(controller.isLocked, isTrue);
    });
  });

  group('AppLockGate', () {
    Future<void> pumpGate(
      WidgetTester tester,
      AppLockController controller, {
      VoidCallback? onTap,
    }) {
      return tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              AppLockGate(controller: controller, child: child!),
          home: Scaffold(
            body: ElevatedButton(
              onPressed: onTap ?? () {},
              child: const Text('Isi rahasia'),
            ),
          ),
        ),
      );
    }

    testWidgets('covers the app and blocks taps while locked', (tester) async {
      final controller = await createController(enabled: true);
      auth.willFail('Verifikasi dibatalkan.');
      var tapped = false;

      await pumpGate(tester, controller, onTap: () => tapped = true);
      await tester.pump();

      expect(find.text('Ceila terkunci'), findsOneWidget);
      expect(find.text('Verifikasi dibatalkan.'), findsOneWidget);
      await tester.tap(find.text('Isi rahasia'), warnIfMissed: false);
      expect(tapped, isFalse);
    });

    testWidgets('shows the app after a successful unlock', (tester) async {
      final controller = await createController(enabled: true);
      auth.willFail();
      await pumpGate(tester, controller);
      await tester.pump();

      auth.willSucceed();
      await tester.tap(find.text('Buka kunci'));
      await tester.pump();

      expect(find.text('Ceila terkunci'), findsNothing);
      expect(find.text('Isi rahasia'), findsOneWidget);
    });

    testWidgets('locks when the app is hidden', (tester) async {
      final controller = await createController(enabled: false);
      auth.willSucceed();
      expect(await controller.setEnabled(true), isNull);
      await pumpGate(tester, controller);
      expect(find.text('Ceila terkunci'), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();

      expect(find.text('Ceila terkunci'), findsOneWidget);
    });
  });

  test('hides the screen contents only while the lock is on', () async {
    SharedPreferences.setMockInitialValues({'app_lock_enabled': true});
    final calls = <bool>[];
    final controller = AppLockController(
      settings,
      auth,
      setScreenSecure: (secure) async => calls.add(secure),
    );
    await controller.init();
    expect(calls, [true]);

    auth.willSucceed();
    expect(await controller.setEnabled(false), isNull);
    expect(calls, [true, false]);
  });
}
