import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('ceila/screen_privacy');

/// Turns Android's FLAG_SECURE on or off, which blanks the recent-apps preview
/// and blocks screenshots. Does nothing on other platforms.
Future<void> setScreenSecure(bool secure) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await _channel.invokeMethod<void>('setSecure', secure);
  } on PlatformException catch (error, stackTrace) {
    // The lock itself still works, so do not block it on this.
    FlutterError.reportError(
      FlutterErrorDetails(exception: error, stack: stackTrace),
    );
  }
}
