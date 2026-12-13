import 'package:flutter/material.dart';
import 'services/api.dart';
import 'services/notify.dart';
import 'screens/login.dart';
import 'screens/shell.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Notify.init();
  final token = await Api.token();
  Widget start = const LoginScreen();
  if (token != null) {
    try {
      final me = await Api.get('/auth/me');
      start = me['credential']?['mustChangePassword'] == true ? const ChangePasswordScreen(forced: true) : const Shell();
    } on ApiException catch (e) {
      if (e.status == 401) await Api.setToken(null); else start = const Shell();
    } catch (_) {
      start = const Shell(); // offline: open the app; screens retry
    }
  }
  runApp(RarevoAtt(home: start));
}

final navKey = GlobalKey<NavigatorState>();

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
      );
}
