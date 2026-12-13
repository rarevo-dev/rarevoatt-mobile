import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class C {
  static const primary = Color(0xFF16845B);
  static const dark = Color(0xFF116B49);
  static const light = Color(0xFFE9F5EE);
  static const bg = Color(0xFFF7F9F8);
  static const text = Color(0xFF202923);
  static const muted = Color(0xFF77817A);
  static const border = Color(0xFFE5EAE6);
  static const warning = Color(0xFFE6A23C);
  static const danger = Color(0xFFDC5555);
  static const leave = Color(0xFF3B5FA8);
  static const holiday = Color(0xFF6A4BAA);
}

const r6 = BorderRadius.all(Radius.circular(6));

Color statusColor(String? s) => switch (s) {
      'PRESENT' || 'WORKING' => C.primary,
      'LATE' || 'HALF_DAY' => C.warning,
      'ABSENT' => C.danger,
      'LEAVE' => C.leave,
      'HOLIDAY' => C.holiday,
      _ => C.muted,
    };

String statusLabel(String? s) => s == null ? 'Not checked in' : (s[0] + s.substring(1).toLowerCase()).replaceAll('_', ' ');

ThemeData buildTheme() {
  final base = ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: C.primary, primary: C.primary, surface: Colors.white));
  final border = OutlineInputBorder(borderRadius: r6, borderSide: const BorderSide(color: C.border));
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(bodyColor: C.text, displayColor: C.text),
    appBarTheme: const AppBarTheme(backgroundColor: Colors.white, foregroundColor: C.text, elevation: 0, scrolledUnderElevation: 0, centerTitle: false, shape: Border(bottom: BorderSide(color: C.border))),
    cardTheme: const CardTheme(color: Colors.white, elevation: 0, margin: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: r6, side: BorderSide(color: C.border))),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Colors.white, isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13), border: border, enabledBorder: border, focusedBorder: border.copyWith(borderSide: const BorderSide(color: C.primary))),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: C.primary, minimumSize: const Size.fromHeight(46), shape: const RoundedRectangleBorder(borderRadius: r6), textStyle: const TextStyle(fontWeight: FontWeight.w600))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(foregroundColor: C.text, minimumSize: const Size.fromHeight(46), side: const BorderSide(color: C.border), shape: const RoundedRectangleBorder(borderRadius: r6))),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: Colors.white, indicatorColor: C.light, height: 64, indicatorShape: const RoundedRectangleBorder(borderRadius: r6), labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w500))),
    dividerColor: C.border,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(), TargetPlatform.iOS: CupertinoPageTransitionsBuilder()}),
  );
}
