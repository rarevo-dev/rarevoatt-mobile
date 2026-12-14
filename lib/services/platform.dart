import 'package:flutter/foundation.dart';

/// Which build this is: the Android/iOS app or the web app (PWA). No dart:io, so it works on the web too.
const bool isWeb = kIsWeb;

/// Platform name the server uses: ANDROID, IOS or WEB.
String platformName() => kIsWeb ? 'WEB' : defaultTargetPlatform == TargetPlatform.iOS ? 'IOS' : 'ANDROID';
