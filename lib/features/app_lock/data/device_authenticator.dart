import 'package:flutter/services.dart';
import 'package:local_auth/error_codes.dart' as auth_error;
import 'package:local_auth/local_auth.dart';

class AuthResult {
  final bool success;
  final String? message;

  const AuthResult.success() : success = true, message = null;
  const AuthResult.failure(String this.message) : success = false;
}

abstract interface class Authenticator {
  Future<AuthResult> authenticate(String reason);
}

/// Verifies the user with the device's biometrics or screen lock
/// (PIN, pattern, password).
class DeviceAuthenticator implements Authenticator {
  final LocalAuthentication _auth;

  DeviceAuthenticator([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  @override
  Future<AuthResult> authenticate(String reason) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
      return ok
          ? const AuthResult.success()
          : const AuthResult.failure('Verifikasi dibatalkan.');
    } on PlatformException catch (error) {
      return AuthResult.failure(switch (error.code) {
        auth_error.passcodeNotSet ||
        auth_error.notAvailable ||
        auth_error.notEnrolled =>
          'Atur kunci layar (PIN, pola, atau sandi) di pengaturan HP '
              'terlebih dahulu.',
        auth_error.lockedOut || auth_error.permanentlyLockedOut =>
          'Terlalu banyak percobaan. Coba lagi nanti.',
        _ => 'Verifikasi gagal (${error.code}).',
      });
    } on MissingPluginException {
      return const AuthResult.failure(
        'Verifikasi tidak didukung di perangkat ini.',
      );
    }
  }
}
