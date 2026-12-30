import 'package:ceila/features/overlay/data/overlay_service.dart';
import 'package:ceila/features/settings/data/settings_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ceila/bubble');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  late bool permission;
  late bool refused;
  late OverlayService service;
  final settings = SettingsRepository();

  setUp(() {
    calls = [];
    permission = true;
    refused = false;
    service = OverlayService(settings);
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (refused && call.method == 'show') {
        throw PlatformException(code: 'START_REFUSED');
      }
      return switch (call.method) {
        'hasPermission' => permission,
        'isActive' => false,
        _ => null,
      };
    });
  });

  test('brings the icon back on app start when it was on', () async {
    SharedPreferences.setMockInitialValues({'overlay_enabled': true});
    await service.start();
    expect(calls, contains('show'));
    expect(service.isEnabled.value, isTrue);
  });

  test('does not start it without the permission', () async {
    SharedPreferences.setMockInitialValues({'overlay_enabled': true});
    permission = false;
    await service.start();
    expect(calls, isNot(contains('show')));
    expect(service.isEnabled.value, isFalse);
  });

  test('remembers that the user dropped the icon on the target', () async {
    SharedPreferences.setMockInitialValues({'overlay_enabled': true});
    await service.start();
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('stopped')),
      (_) {},
    );
    expect(service.isEnabled.value, isFalse);
    expect(await settings.getOverlayEnabled(), isFalse);
  });

  test('tries again on return when Android refused to start it', () async {
    SharedPreferences.setMockInitialValues({'overlay_enabled': true});
    refused = true;
    await service.start();
    expect(service.isEnabled.value, isFalse);

    refused = false;
    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(service.isEnabled.value, isTrue);
  });
}
