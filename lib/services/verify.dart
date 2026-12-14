import 'dart:convert';
import 'package:local_auth/local_auth.dart';
import 'api.dart';
import 'platform.dart';
import 'web_bridge.dart';

/// Fingerprint / Face ID confirmation for check-in.
/// App: the phone's own fingerprint/face unlock. Web app: a passkey (Face ID / Touch ID) whose signature the
/// server checks, set up automatically the first time on this device.
class Verify {
  static Future<bool> biometricAvailable() async {
    if (isWeb) return WebBridge.webAuthnAvailable();
    try {
      final a = LocalAuthentication();
      return await a.isDeviceSupported() && await a.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  /// Returns null if not confirmed. In the web app the result is the signed confirmation to send with the
  /// punch; in the phone app it is an empty string (the OS already checked).
  static Future<String?> biometric(String reason) async {
    if (!isWeb) {
      final ok = await LocalAuthentication().authenticate(localizedReason: reason, options: const AuthenticationOptions(stickyAuth: true)).catchError((_) => false);
      return ok ? '' : null;
    }
    final status = await Api.get('/me/webauthn');
    if (status['setUp'] != true) {
      final opts = Map<String, dynamic>.from(await Api.post('/me/webauthn/register-options'));
      final reg = await WebBridge.startRegistration(opts);
      await Api.post('/me/webauthn/register', {'response': reg});
    }
    final opts = Map<String, dynamic>.from(await Api.post('/me/webauthn/auth-options'));
    final res = await WebBridge.startAuthentication(opts);
    return jsonEncode(res);
  }
}
