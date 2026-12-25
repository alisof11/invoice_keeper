import 'dart:io';

import 'package:flutter/material.dart';

import '../services/app_settings_service.dart';
import '../services/backup_service.dart';
import '../services/device_auth_service.dart';
import '../services/google_drive_service.dart';
import '../theme/app_theme.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  // النسخ المحلي
  List<BackupInfo> _backups = [];
  bool _isLoading = true;
  bool _isBusy = false;

  // النسخ السحابي (Google Drive)
  String? _driveEmail;
  List<DriveBackupFile> _driveBackups = [];
  bool _isDriveLoading = false;
  bool _isDriveBusy = false;

  @override
  void initState() {
    super.initState();
    _loadBackups();
    _initDrive();
  }

  Future<void> _loadBackups() async {
    setState(() => _isLoading = true);
    try {
      final items = await BackupService.listLocalBackups();
      if (!mounted) return;
      setState(() {
        _backups = items;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _initDrive() async {
    setState(() => _isDriveLoading = true);
    try {
      final account = await GoogleDriveService.instance.signIn(silentOnly: true);
      if (!mounted) return;
      setState(() {
        _driveEmail =
            account?.email ?? GoogleDriveService.instance.connectedEmail;
      });
      if (account != null) {
        await _loadDriveBackups();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _driveEmail = GoogleDriveService.instance.connectedEmail;
      });
    } finally {
      if (mounted) setState(() => _isDriveLoading = false);
    }
  }

  Future<void> _loadDriveBackups() async {
    setState(() => _isDriveLoading = true);
    try {
      final files = await GoogleDriveService.instance.listBackups();
      if (!mounted) return;
      setState(() {
        _driveBackups = files;
        _isDriveLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isDriveLoading = false);
      _showSnack(
        AppSettingsService.instance.isArabic
            ? 'تعذر جلب نسخ Google Drive: $e'
            : 'Failed to load Google Drive backups: $e',
        isError: true,
      );
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppTheme.danger : AppTheme.primaryDark,
      ),
    );
  }

  String _formatSize(int bytes, bool isAr) {
    if (bytes < 1024) return isAr ? '$bytes بايت' : '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }

  String _formatDate(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  // ==================== دوال Google Drive ====================

  Future<void> _signInDrive() async {
    final isAr = AppSettingsService.instance.isArabic;
    setState(() => _isDriveBusy = true);
    try {
      DeviceAuthService.instance.skipLockOnce();
      final account = await GoogleDriveService.instance.signIn();
      if (!mounted) return;
      setState(() => _driveEmail = account?.email);
      if (account != null) {
        await _loadDriveBackups();
        _showSnack(
          isAr
              ? 'تم تسجيل الدخول بحساب: ${account.email}'
              : 'Signed in as: ${account.email}',
        );
      }
    } catch (e) {
      _showSnack(
        isAr
            ? 'تعذر تسجيل الدخول بحساب Google: $e'
            : 'Google sign-in failed: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isDriveBusy = false);
    }
  }

  Future<void> _switchDriveAccount() async {
    final isAr = AppSettingsService.instance.isArabic;
    setState(() => _isDriveBusy = true);
    try {
      DeviceAuthService.instance.skipLockOnce();
      final account = await GoogleDriveService.instance.switchAccount();
      if (!mounted) return;
      setState(() {
        _driveEmail = account?.email;
        _driveBackups = [];
      });
      if (account != null) {
        await _loadDriveBackups();
        _showSnack(
          isAr
              ? 'تم التبديل إلى الحساب: ${account.email}'
              : 'Switched to: ${account.email}',
        );
      }
    } catch (e) {
      _showSnack(
        isAr ? 'تعذر تبديل الحساب: $e' : 'Failed to switch account: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isDriveBusy = false);
    }
  }

  Future<void> _signOutDrive() async {
    final isAr = AppSettingsService.instance.isArabic;
    setState(() => _isDriveBusy = true);
    try {
      await GoogleDriveService.instance.signOut();
      if (!mounted) return;
      setState(() {
        _driveEmail = null;
        _driveBackups = [];
      });
      _showSnack(
        isAr
            ? 'تم تسجيل الخروج من Google Drive'
            : 'Signed out from Google Drive',
      );
    } catch (e) {
      _showSnack(
        isAr ? 'تعذر تسجيل الخروج: $e' : 'Sign-out failed: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isDriveBusy = false);
    }
  }

  Future<void> _uploadDriveBackup() async {
    final isAr = AppSettingsService.instance.isArabic;
    setState(() => _isDriveBusy = true);
    try {
      final uploaded = await GoogleDriveService.instance.uploadBackup();
      if (!mounted) return;
      setState(() {
        _driveEmail = GoogleDriveService.instance.connectedEmail ?? _driveEmail;
      });
      await _loadDriveBackups();
      _showSnack(
        isAr
            ? 'تم رفع النسخة إلى Google Drive: ${uploaded.name}'
            : 'Uploaded to Google Drive: ${uploaded.name}',
      );
    } catch (e) {
      _showSnack(
        isAr
            ? 'فشل رفع النسخة إلى Google Drive: $e'
            : 'Failed to upload to Google Drive: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isDriveBusy = false);
    }
  }

  Future<void> _confirmRestoreDrive(DriveBackupFile file) async {
    final isAr = AppSettingsService.instance.isArabic;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceOf(dialogContext),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              const Icon(Icons.cloud_download_rounded, color: AppTheme.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr ? 'تأكيد الاستعادة السحابية' : 'Confirm Cloud Restore',
                  style: const TextStyle(
                    color: AppTheme.warning,
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            isAr
                ? 'سيتم استبدال البيانات الحالية بالنسخة السحابية "${file.name}".\nسيتم حفظ نسخة أمان مؤقتة تلقائياً أثناء الاستعادة.'
                : 'Current data will be replaced with cloud backup "${file.name}".\nA temporary safety backup will be created automatically.',
            style: TextStyle(
              fontSize: 13.5,
              color: AppTheme.textPrimaryOf(dialogContext),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.warning,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(isAr ? 'استعادة' : 'Restore'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _isDriveBusy = true);
    try {
      await GoogleDriveService.instance.restoreBackup(file.id);
      await _loadBackups();
      _showSnack(
        isAr
            ? 'تمت استعادة النسخة من Google Drive بنجاح'
            : 'Restored backup from Google Drive successfully',
      );
    } catch (e) {
      _showSnack(
        isAr
            ? 'فشلت الاستعادة من Google Drive: $e'
            : 'Cloud restore failed: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isDriveBusy = false);
    }
  }

  Future<void> _deleteDriveBackup(DriveBackupFile file) async {
    final isAr = AppSettingsService.instance.isArabic;
    final authResult =
        await DeviceAuthService.instance.confirmDeleteWithDeviceLock(
      reason: isAr
          ? 'أدخل رمز الهاتف أو النمط لتأكيد حذف النسخة السحابية "${file.name}"'
          : 'Authenticate to delete cloud backup "${file.name}"',
    );
    if (!authResult.isSuccess) {
      _showSnack(
        authResult.message ??
            (isAr ? 'تم إلغاء التحقق.' : 'Authentication cancelled.'),
        isError: true,
      );
      return;
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceOf(dialogContext),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: AppTheme.danger),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr ? 'حذف من Google Drive' : 'Delete from Google Drive',
                  style: const TextStyle(
                    color: AppTheme.danger,
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            isAr
                ? 'هل أنت متأكد من حذف النسخة "${file.name}" من Google Drive؟'
                : 'Are you sure you want to delete "${file.name}" from Google Drive?',
            style: TextStyle(
              fontSize: 13.5,
              color: AppTheme.textPrimaryOf(dialogContext),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(isAr ? 'حذف' : 'Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _isDriveBusy = true);
    try {
      await GoogleDriveService.instance.deleteBackup(file.id);
      await _loadDriveBackups();
      _showSnack(
        isAr
            ? 'تم حذف النسخة من Google Drive'
            : 'Deleted backup from Google Drive',
      );
    } catch (e) {
      _showSnack(
        isAr
            ? 'تعذر حذف النسخة من Google Drive: $e'
            : 'Failed to delete from Google Drive: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isDriveBusy = false);
    }
  }

  // ==================== دوال النسخ المحلي ====================

  Future<void> _createBackup() async {
    final isAr = AppSettingsService.instance.isArabic;
    setState(() => _isBusy = true);
    try {
      final file = await BackupService.createLocalBackup();
      await _loadBackups();
      final fileName = file.path.split(Platform.pathSeparator).last;
      _showSnack(
        isAr
            ? 'تم إنشاء نسخة احتياطية: $fileName'
            : 'Local backup created: $fileName',
      );
    } catch (e) {
      _showSnack(
        isAr
            ? 'تعذر إنشاء النسخة الاحتياطية: $e'
            : 'Failed to create backup: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _shareBackup(BackupInfo info) async {
    final isAr = AppSettingsService.instance.isArabic;
    setState(() => _isBusy = true);
    try {
      DeviceAuthService.instance.skipLockOnce();
      await BackupService.shareBackupFile(File(info.path));
    } catch (e) {
      _showSnack(
        isAr
            ? 'تعذر مشاركة النسخة الاحتياطية: $e'
            : 'Failed to share backup: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _confirmRestore(BackupInfo info) async {
    final isAr = AppSettingsService.instance.isArabic;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceOf(dialogContext),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              const Icon(Icons.restore_rounded, color: AppTheme.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr ? 'تأكيد الاستعادة' : 'Confirm Restore',
                  style: const TextStyle(
                    color: AppTheme.warning,
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            isAr
                ? 'سيتم استبدال البيانات الحالية بالنسخة "${info.name}".\nسيتم حفظ نسخة أمان تلقائية للبيانات الحالية قبل الاستعادة.'
                : 'Current data will be replaced with "${info.name}".\nA safety backup will be created automatically before restoring.',
            style: TextStyle(
              fontSize: 13.5,
              color: AppTheme.textPrimaryOf(dialogContext),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.warning,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(isAr ? 'استعادة' : 'Restore'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _isBusy = true);
    try {
      await BackupService.restoreFromFile(info.path);
      await _loadBackups();
      _showSnack(
        isAr
            ? 'تمت استعادة النسخة الاحتياطية بنجاح'
            : 'Backup restored successfully',
      );
    } catch (e) {
      _showSnack(
        isAr ? 'فشلت الاستعادة: $e' : 'Restore failed: $e',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _deleteBackup(BackupInfo info) async {
    final isAr = AppSettingsService.instance.isArabic;
    final authResult =
        await DeviceAuthService.instance.confirmDeleteWithDeviceLock(
      reason: isAr
          ? 'أدخل رمز الهاتف أو النمط لتأكيد حذف النسخة "${info.name}"'
          : 'Authenticate to delete backup "${info.name}"',
    );
    if (!authResult.isSuccess) {
      _showSnack(
        authResult.message ??
            (isAr ? 'تم إلغاء التحقق.' : 'Authentication cancelled.'),
        isError: true,
      );
      return;
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surfaceOf(dialogContext),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: AppTheme.danger),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAr ? 'تأكيد الحذف' : 'Confirm Delete',
                  style: const TextStyle(
                    color: AppTheme.danger,
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            isAr
                ? 'هل أنت متأكد من حذف النسخة الاحتياطية "${info.name}"؟'
                : 'Are you sure you want to delete "${info.name}"?',
            style: TextStyle(
              fontSize: 13.5,
              color: AppTheme.textPrimaryOf(dialogContext),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(isAr ? 'إلغاء' : 'Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(isAr ? 'حذف' : 'Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    await BackupService.deleteBackupFile(info.path);
    await _loadBackups();
    _showSnack(
      isAr ? 'تم حذف النسخة الاحتياطية' : 'Backup deleted',
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final isAr = settings.isArabic;
        final bool anyBusy = _isBusy || _isDriveBusy;
        final primaryAccent =
            AppTheme.isDark(context) ? AppTheme.primaryLight : AppTheme.primary;

        return Scaffold(
          appBar: AppBar(
            title: Text(isAr ? 'النسخ الاحتياطي' : 'Backup & Restore'),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // ==================== قسم Google Drive ====================
              Container(
                padding: const EdgeInsets.all(16),
                decoration: AppTheme.cardDecorationOf(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.add_to_drive_rounded, color: primaryAccent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isAr
                                ? 'النسخ الاحتياطي السحابي (Google Drive)'
                                : 'Cloud Backup (Google Drive)',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPrimaryOf(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _driveEmail == null
                          ? (isAr
                              ? 'سجّل الدخول بأي حساب Gmail لرفع واستعادة نسخك الاحتياطية بأمان على حسابك في Google Drive.'
                              : 'Sign in with a Google account to safely upload and restore backups on Google Drive.')
                          : (isAr
                              ? 'الحساب المتصل: $_driveEmail'
                              : 'Connected account: $_driveEmail'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_driveEmail == null)
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: anyBusy ? null : _signInDrive,
                          icon: _isDriveBusy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.login_rounded),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _isDriveBusy
                                  ? (isAr
                                      ? 'جاري تسجيل الدخول...'
                                      : 'Signing in...')
                                  : (isAr
                                      ? 'تسجيل الدخول بحساب Google'
                                      : 'Sign in with Google'),
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      )
                    else ...[
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: anyBusy ? null : _uploadDriveBackup,
                          icon: _isDriveBusy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.cloud_upload_rounded),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _isDriveBusy
                                  ? (isAr
                                      ? 'جاري التنفيذ...'
                                      : 'Working...')
                                  : (isAr
                                      ? 'رفع نسخة احتياطية إلى Drive'
                                      : 'Upload Backup to Drive'),
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 44,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: anyBusy ? null : _loadDriveBackups,
                                icon:
                                    const Icon(Icons.refresh_rounded, size: 17),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    isAr ? 'تحديث' : 'Refresh',
                                    maxLines: 1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SizedBox(
                              height: 44,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: anyBusy ? null : _switchDriveAccount,
                                icon: const Icon(
                                  Icons.switch_account_rounded,
                                  size: 17,
                                ),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    isAr ? 'تبديل الحساب' : 'Switch Account',
                                    maxLines: 1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          SizedBox(
                            height: 44,
                            width: 44,
                            child: IconButton(
                              tooltip: isAr ? 'تسجيل الخروج' : 'Sign Out',
                              onPressed: anyBusy ? null : _signOutDrive,
                              icon: const Icon(
                                Icons.logout_rounded,
                                color: AppTheme.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

              if (_driveEmail != null) ...[
                const SizedBox(height: 14),
                Text(
                  isAr
                      ? 'النسخ المحفوظة على Google Drive'
                      : 'Saved Google Drive Backups',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimaryOf(context),
                  ),
                ),
                const SizedBox(height: 10),
                if (_isDriveLoading)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_driveBackups.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: AppTheme.cardDecorationOf(context),
                    child: Center(
                      child: Text(
                        isAr
                            ? 'لا توجد نسخ محفوظة على Google Drive بعد'
                            : 'No Google Drive backups yet',
                        style: TextStyle(
                          color: AppTheme.textSecondaryOf(context),
                        ),
                      ),
                    ),
                  )
                else
                  ..._driveBackups.map((f) {
                    final dateText = f.modifiedTime != null
                        ? _formatDate(f.modifiedTime!)
                        : (isAr ? 'تاريخ غير معروف' : 'Unknown date');
                    final sizeText = f.sizeBytes != null
                        ? _formatSize(f.sizeBytes!, isAr)
                        : '';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: AppTheme.cardDecorationOf(context),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: AppTheme.textPrimaryOf(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            sizeText.isEmpty
                                ? dateText
                                : '$dateText • $sizeText',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondaryOf(context),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: anyBusy
                                      ? null
                                      : () => _confirmRestoreDrive(f),
                                  icon: const Icon(
                                    Icons.cloud_download_rounded,
                                    size: 17,
                                  ),
                                  label: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      isAr
                                          ? 'استعادة من Drive'
                                          : 'Restore from Drive',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: isAr
                                    ? 'حذف من Drive'
                                    : 'Delete from Drive',
                                onPressed: anyBusy
                                    ? null
                                    : () => _deleteDriveBackup(f),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: AppTheme.danger,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
              ],

              const SizedBox(height: 22),

              // ==================== قسم النسخ المحلي ====================
              Container(
                padding: const EdgeInsets.all(16),
                decoration: AppTheme.cardDecorationOf(context),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.save_alt_rounded, color: primaryAccent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isAr
                                ? 'نسخ احتياطي محلي ومشاركة'
                                : 'Local Backup & Share',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPrimaryOf(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isAr
                          ? 'يحفظ نسخة كاملة من قاعدة البيانات (التجار، الأصناف، الفواتير، الحركات) ويمكنك مشاركتها عبر واتساب أو أي تطبيق آخر.'
                          : 'Saves a full copy of your database (traders, items, invoices, transactions) ready to share via WhatsApp or other apps.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: anyBusy ? null : _createBackup,
                        icon: _isBusy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.backup_rounded),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _isBusy
                                ? (isAr ? 'جاري التنفيذ...' : 'Working...')
                                : (isAr
                                    ? 'إنشاء نسخة احتياطية الآن'
                                    : 'Create Local Backup Now'),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Text(
                isAr ? 'النسخ المحفوظة على الجهاز' : 'Saved Local Backups',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textPrimaryOf(context),
                ),
              ),
              const SizedBox(height: 10),
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_backups.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: AppTheme.cardDecorationOf(context),
                  child: Center(
                    child: Text(
                      isAr
                          ? 'لا توجد نسخ احتياطية محفوظة بعد'
                          : 'No local backups saved yet',
                      style: TextStyle(
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                  ),
                )
              else
                ..._backups.map((b) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: AppTheme.cardDecorationOf(context),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          b.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                            color: AppTheme.textPrimaryOf(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_formatDate(b.modified)} • ${_formatSize(b.sizeBytes, isAr)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondaryOf(context),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed:
                                    anyBusy ? null : () => _shareBackup(b),
                                icon:
                                    const Icon(Icons.share_rounded, size: 17),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(isAr ? 'مشاركة' : 'Share'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed:
                                    anyBusy ? null : () => _confirmRestore(b),
                                icon: const Icon(
                                  Icons.restore_rounded,
                                  size: 17,
                                ),
                                label: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(isAr ? 'استعادة' : 'Restore'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: isAr ? 'حذف' : 'Delete',
                              onPressed:
                                  anyBusy ? null : () => _deleteBackup(b),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: AppTheme.danger,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }
}