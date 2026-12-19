import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme.dart';
import 'api.dart';
import 'platform.dart';

const _key = 'locationDisclosed';

Future<void> openPrivacyPolicy() => launchUrl(Uri.parse('$apiUrl/privacy'), mode: LaunchMode.externalApplication);

/// The employee has read what location is used for and agreed. Until then the app never asks Android for it.
Future<bool> locationDisclosed() async => isWeb || ((await SharedPreferences.getInstance()).getBool(_key) ?? false);

/// Says what location is used for, also when the app is closed, before Android's own question. Google Play requires
/// this text and an answer by a button: going back or tapping beside it is not a yes.
Future<bool> askLocationConsent(BuildContext context) async {
  if (await locationDisclosed()) return true;
  if (!context.mounted) return false;
  final yes = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      shape: const RoundedRectangleBorder(borderRadius: r6),
      icon: const Icon(Icons.location_on, color: C.primary, size: 40),
      title: const Text('Use of your location', textAlign: TextAlign.center),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('RarevoAtt collects location data to record when you arrive at and leave the office (check-in, breaks, client visits and check-out), even when the app is closed or not in use.', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),
        const Text('Your location is sent to your company\'s attendance system and seen by your company\'s admins. It is not used for advertising and not sold.', style: TextStyle(fontSize: 13)),
        const SizedBox(height: 6),
        TextButton(style: TextButton.styleFrom(padding: EdgeInsets.zero), onPressed: openPrivacyPolicy, child: const Text('Privacy policy')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')), FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(110, 40)), onPressed: () => Navigator.pop(c, true), child: const Text('I agree'))],
    ),
  );
  if (yes == true) await (await SharedPreferences.getInstance()).setBool(_key, true);
  return yes == true;
}
