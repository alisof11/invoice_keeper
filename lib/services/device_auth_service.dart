import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DeviceAuthStatus {
  success,
  cancelledOrFailed,
  notConfigured,
  lockedOut,
  error,
}

class DeviceAuthResult {
  final DeviceAuthStatus status;
  final String? message;

  const DeviceAuthResult({
    required this.status,
    this.message,
  });

  bool get isSuccess => status == DeviceAuthStatus.success;
}

class DeviceAuthService {
  DeviceAuthService._();
  static final DeviceAuthService instance = DeviceAuthService._();

  static const String _lockEnabledKey = 'app_lock_enabled';

  final LocalAuthentication _auth = LocalAuthentication();
  bool _isAuthenticating = false;
  DateTime? _lastAuthFinishedAt;
  bool _skipNextResumeLock = false;

  bool get isAuthenticating => _isAuthenticating;

  bool get recentlyAuthenticated {
    final DateTime? last = _lastAuthFinishedAt;
    if (last == null) return false;
    return DateTime.now().difference(last) < const Duration(seconds: 2);
  }

  void skipLockOnce() {
    _skipNextResumeLock = true;
  }

  bool consumeSkipLockOnce() {
    if (_skipNextResumeLock) {
      _skipNextResumeLock = false;
      return true;
    }
    return false;
  }

  Future<bool> isLockEnabled() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_lockEnabledKey) ?? false;
  }

  Future<void> setLockEnabled(bool enabled) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_lockEnabledKey, enabled);
  }

  Future<bool> isDeviceLockSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } on PlatformException {
      return false;
    }
  }

  Future<DeviceAuthResult> authenticate({
    required String reason,
  }) async {
    if (_isAuthenticating) {
      return const DeviceAuthResult(
        status: DeviceAuthStatus.cancelledOrFailed,
      );
    }

    _isAuthenticating = true;
    try {
      final bool supported = await _auth.isDeviceSupported();
      if (!supported) {
        return const DeviceAuthResult(
          status: DeviceAuthStatus.notConfigured,
          message:
              'يرجى تعيين رمز قفل أو نمط أو بصمة للهاتف من إعدادات الجهاز أولاً.',
        );
      }

      final bool ok = await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );

      if (ok) {
        return const DeviceAuthResult(status: DeviceAuthStatus.success);
      }

      return const DeviceAuthResult(
        status: DeviceAuthStatus.cancelledOrFailed,
        message: 'لم يتم التحقق من قفل الهاتف.',
      );
    } on PlatformException catch (e) {
      switch (e.code) {
        case 'PasscodeNotSet':
        case 'NotEnrolled':
        case 'NotAvailable':
          return const DeviceAuthResult(
            status: DeviceAuthStatus.notConfigured,
            message:
                'لا يوجد قفل مفعّل على الهاتف. فعّل رمزاً أو نمطاً من إعدادات الجهاز أولاً.',
          );
        case 'LockedOut':
        case 'PermanentlyLockedOut':
          return const DeviceAuthResult(
            status: DeviceAuthStatus.lockedOut,
            message:
                'تم إيقاف التحقق مؤقتاً بسبب محاولات خاطئة متكررة. حاول بعد قليل.',
          );
        default:
          return DeviceAuthResult(
            status: DeviceAuthStatus.error,
            message: 'تعذر تشغيل قفل الهاتف: ${e.message ?? e.code}',
          );
      }
    } catch (e) {
      return DeviceAuthResult(
        status: DeviceAuthStatus.error,
        message: 'حدث خطأ غير متوقع أثناء التحقق: $e',
      );
    } finally {
      _isAuthenticating = false;
      _lastAuthFinishedAt = DateTime.now();
    }
  }

  Future<DeviceAuthResult> confirmDeleteWithDeviceLock({
    String reason = 'أدخل رمز الهاتف أو النمط لتأكيد الحذف',
  }) async {
    final bool enabled = await isLockEnabled();
    if (!enabled) {
      return const DeviceAuthResult(status: DeviceAuthStatus.success);
    }
    return authenticate(reason: reason);
  }
}