import 'package:flutter/material.dart';

import '../services/device_auth_service.dart';
import '../theme/app_theme.dart';

class AppLockGate extends StatefulWidget {
  final Widget child;

  const AppLockGate({
    super.key,
    required this.child,
  });

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool _isCheckingInitial = true;
  bool _isLocked = false;
  bool _isUnlocking = false;
  bool _wentToBackground = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkInitialLock();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _checkInitialLock() async {
    final bool enabled = await DeviceAuthService.instance.isLockEnabled();
    if (!mounted) return;

    setState(() {
      _isCheckingInitial = false;
      _isLocked = enabled;
    });

    if (enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _unlock();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      if (!DeviceAuthService.instance.isAuthenticating) {
        _wentToBackground = true;
      }
      return;
    }

    if (state == AppLifecycleState.resumed) {
      if (!_wentToBackground) return;
      _wentToBackground = false;

      if (DeviceAuthService.instance.consumeSkipLockOnce()) return;
      if (DeviceAuthService.instance.isAuthenticating ||
          DeviceAuthService.instance.recentlyAuthenticated) {
        return;
      }

      _reLockIfNeeded();
    }
  }

  Future<void> _reLockIfNeeded() async {
    final bool enabled = await DeviceAuthService.instance.isLockEnabled();
    if (!mounted || !enabled) return;

    if (!_isLocked) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        _isLocked = true;
        _errorMessage = null;
      });
    }
    await _unlock();
  }

  Future<void> _unlock() async {
    if (_isUnlocking) return;

    setState(() {
      _isUnlocking = true;
      _errorMessage = null;
    });

    FocusManager.instance.primaryFocus?.unfocus();

    final DeviceAuthResult result = await DeviceAuthService.instance.authenticate(
      reason: 'أدخل رمز الهاتف أو النمط أو البصمة لفتح التطبيق',
    );

    if (!mounted) return;

    if (result.isSuccess) {
      setState(() {
        _isLocked = false;
        _isUnlocking = false;
        _errorMessage = null;
      });
      return;
    }

    if (result.status == DeviceAuthStatus.notConfigured) {
      await DeviceAuthService.instance.setLockEnabled(false);
      if (!mounted) return;
      setState(() {
        _isLocked = false;
        _isUnlocking = false;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _isLocked = true;
      _isUnlocking = false;
      _errorMessage = result.message ?? 'لم يتم فتح القفل، حاول مرة أخرى.';
    });
  }

  Widget _buildLockScreen() {
    return Material(
      color: AppTheme.primaryDark,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.lock_rounded,
                    size: 42,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  'التطبيق مقفل',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'استخدم كلمة مرور الهاتف أو النمط أو البصمة للوصول إلى بياناتك',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _errorMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppTheme.primaryDark,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _isUnlocking ? null : _unlock,
                    icon: _isUnlocking
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: AppTheme.primaryDark,
                            ),
                          )
                        : const Icon(Icons.lock_open_rounded),
                    label: Text(
                      _isUnlocking ? 'جاري التحقق...' : 'فتح القفل',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Offstage(
          offstage: _isCheckingInitial || _isLocked,
          child: widget.child,
        ),
        if (_isCheckingInitial)
          const Positioned.fill(
            child: ColoredBox(
              color: AppTheme.primaryDark,
              child: Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            ),
          ),
        if (!_isCheckingInitial && _isLocked)
          Positioned.fill(
            child: _buildLockScreen(),
          ),
      ],
    );
  }
}