import 'dart:io';

/// Errors that mean "could not reach the server" on Android/iOS.
bool isPlatformNetworkError(Object e) => e is SocketException || e is HandshakeException;
