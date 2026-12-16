 import 'dart:io';
import 'package:chatbox/core/config/app_environment.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges to Android's [NestKeepAliveService] foreground service so the
/// Firebase RTDB listener stays connected while the app is backgrounded or
/// the phone is in sleep mode.
class BackgroundKeepAliveService {
  BackgroundKeepAliveService._();

  static const MethodChannel _channel =
      MethodChannel('com.ourplace.nest/background_service');

  static bool _running = false;

  static Future<void> start() async {
    if (!AppEnvironment.isProduction || kIsWeb || !Platform.isAndroid || _running) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('startKeepAlive');
      _running = true;
    } catch (e) {
      debugPrint('BackgroundKeepAliveService: start notice: $e');
    }
  }

  static Future<void> stop() async {
    if (!AppEnvironment.isProduction || kIsWeb || !Platform.isAndroid || !_running) {
      _running = false;
      return;
    }
    try {
      await _channel.invokeMethod<bool>('stopKeepAlive');
    } catch (e) {
      debugPrint('BackgroundKeepAliveService: stop notice: $e');
    } finally {
      _running = false;
    }
  }
}
