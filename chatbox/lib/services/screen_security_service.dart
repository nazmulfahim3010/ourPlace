import 'dart:io';
import 'package:chatbox/core/config/app_environment.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Controls Android `WindowManager.LayoutParams.FLAG_SECURE` dynamically.
///
/// Screenshots and screen recording are blocked by default (`secure = true`),
/// and temporarily allowed (`secure = false`) only while viewing a chat with
/// an active, unexpired partner permission grant.
class ScreenSecurityService {
  ScreenSecurityService._();

  static const MethodChannel _channel =
      MethodChannel('com.ourplace.nest/screen_security');

  static bool _isSecure = true;
  static bool get isSecure => _isSecure;

  static Future<void> setSecure(bool secure) async {
    _isSecure = secure;
    if (!AppEnvironment.isProduction || kIsWeb || !Platform.isAndroid) {
      return;
    }
    try {
      await _channel.invokeMethod<bool>('setSecure', {'secure': secure});
    } catch (e) {
      debugPrint('ScreenSecurityService: setSecure($secure) notice: $e');
    }
  }
}

