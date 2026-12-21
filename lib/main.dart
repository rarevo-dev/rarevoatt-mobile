import 'dart:async';
import 'package:flutter/material.dart';
import 'services/api.dart';
import 'services/cleanup.dart';
import 'services/notify.dart';
import 'screens/login.dart';
import 'screens/shell.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  clearOldFiles(); // old update files: not waited for
  // Never let a plugin failure stop the app from opening.
  try {
    await Notify.init().timeout(const Duration(seconds: 5));
  } catch (e) {
    debugPrint('Notify.init failed: $e');
  }
  Widget start = const LoginScreen();
  try {
    final token = await Api.token();
    if (token != null) {
      try {
        final me = await Api.get('/auth/me');
        start = me['credential']?['mustChangePassword'] == true ? const ChangePasswordScreen(forced: true) : const Shell();
      } on ApiException catch (e) {
        if (e.status == 401 || e.status == 403) {
          await Api.setToken(null);
          if (e.message == 'DEVICE_LOGGED_OUT') start = const LoginScreen(message: 'You were logged out on this device by your admin. Log in again to continue.');
        } else {
          start = const Shell();
        }
      } catch (_) {
        start = const Shell(); // offline: open the app; screens retry
      }
    }
  } catch (e) {
    debugPrint('Startup failed: $e');
  }
  Api.loggedOut.addListener(_onLoggedOut);
  runApp(RarevoAtt(home: start));
}

final navKey = GlobalKey<NavigatorState>();

/// The server ended this device's session (admin logged it out): go back to the login screen.
void _onLoggedOut() async {
  final m = Api.loggedOut.value;
  if (m == null) return;
  await Api.setToken(null);
  navKey.currentState?.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => LoginScreen(message: m)), (_) => false);
}

class RarevoAtt extends StatelessWidget {
  final Widget home;
  const RarevoAtt({super.key, required this.home});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'RarevoAtt',
        debugShowCheckedModeBanner: false,
        navigatorKey: navKey,
        theme: buildTheme(),
        home: home,
        // Web app on a computer or tablet: the phone-width screens in the middle, not stuck to the left.
        builder: (context, child) => ColoredBox(color: const Color(0xFFF1F4F2), child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: child))),
      );
}
