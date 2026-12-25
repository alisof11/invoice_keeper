import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../database/db_helper.dart';

class _BearerAuthClient extends http.BaseClient {
  final String _accessToken;
  final http.Client _inner = http.Client();

  _BearerAuthClient(this._accessToken);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['Authorization'] = 'Bearer $_accessToken';
    return _inner.send(request);
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}

class DriveBackupFile {
  final String id;
  final String name;
  final DateTime? modifiedTime;
  final int? sizeBytes;

  DriveBackupFile({
    required this.id,
    required this.name,
    this.modifiedTime,
    this.sizeBytes,
  });
}

class GoogleDriveService {
  GoogleDriveService._();
  static final GoogleDriveService instance = GoogleDriveService._();

  static const String _serverClientId =
      '1010655803030-rm51jarvla8sii8jafconj1qf8nb3d94.apps.googleusercontent.com';
  static const String _folderName = 'InvoiceKeeper_Backups';
  static const String _dbFileName = 'invoice_keeper.db';
  static const String _savedEmailKey = 'google_drive_saved_email';
  static const List<String> _scopes = <String>[
    drive.DriveApi.driveFileScope,
  ];

  bool _initialized = false;
  GoogleSignInAccount? _currentUser;
  String? _savedEmail;

  GoogleSignInAccount? get currentUser => _currentUser;
  String? get connectedEmail => _currentUser?.email ?? _savedEmail;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await GoogleSignIn.instance.initialize(
      serverClientId: _serverClientId,
    );
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    _savedEmail = prefs.getString(_savedEmailKey);
    _initialized = true;
  }

  Future<void> _saveEmail(String? email) async {
    _savedEmail = email;
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (email == null || email.isEmpty) {
      await prefs.remove(_savedEmailKey);
    } else {
      await prefs.setString(_savedEmailKey, email);
    }
  }

  Future<GoogleSignInAccount?> signIn({bool silentOnly = false}) async {
    await _ensureInitialized();

    if (_currentUser != null) {
      return _currentUser;
    }

    // محاولة استعادة الجلسة بصمت دائماً قبل فتح نافذة اختيار الحساب
    try {
      final Future<GoogleSignInAccount?>? attempt =
          GoogleSignIn.instance.attemptLightweightAuthentication();
      final GoogleSignInAccount? silentAccount =
          attempt != null ? await attempt : null;
      if (silentAccount != null) {
        _currentUser = silentAccount;
        await _saveEmail(silentAccount.email);
        return silentAccount;
      }
    } catch (_) {
      // في حال فشل الدخول الصامت نتابع للدخول التفاعلي إذا لم يكن silentOnly
    }

    if (silentOnly) {
      return null;
    }

    final GoogleSignInAccount account =
        await GoogleSignIn.instance.authenticate(scopeHint: _scopes);
    _currentUser = account;
    await _saveEmail(account.email);
    return account;
  }

  Future<GoogleSignInAccount?> switchAccount() async {
    await signOut();
    return signIn(silentOnly: false);
  }

  Future<void> signOut() async {
    await _ensureInitialized();
    await GoogleSignIn.instance.signOut();
    _currentUser = null;
    await _saveEmail(null);
  }

  Future<drive.DriveApi?> _getDriveApi({
    bool allowInteractiveSignIn = true,
  }) async {
    final GoogleSignInAccount? account =
        await signIn(silentOnly: !allowInteractiveSignIn);
    if (account == null) {
      return null;
    }

    GoogleSignInClientAuthorization? auth = await account.authorizationClient
        .authorizationForScopes(_scopes);

    if (auth == null && allowInteractiveSignIn) {
      auth = await account.authorizationClient.authorizeScopes(_scopes);
    }

    if (auth == null || auth.accessToken.isEmpty) {
      throw Exception('تعذر الحصول على صلاحية الوصول إلى Google Drive.');
    }

    final http.Client authClient = _BearerAuthClient(auth.accessToken);
    return drive.DriveApi(authClient);
  }

  Future<String> _getOrCreateBackupFolderId(drive.DriveApi api) async {
    final String safeName = _folderName.replaceAll("'", "\\'");
    final drive.FileList existing = await api.files.list(
      q: "mimeType = 'application/vnd.google-apps.folder' "
          "and name = '$safeName' "
          "and trashed = false",
      spaces: 'drive',
      $fields: 'files(id, name)',
    );

    final List<drive.File>? files = existing.files;
    if (files != null && files.isNotEmpty && files.first.id != null) {
      return files.first.id!;
    }

    final drive.File folderMetadata = drive.File()
      ..name = _folderName
      ..mimeType = 'application/vnd.google-apps.folder';

    final drive.File created = await api.files.create(
      folderMetadata,
      $fields: 'id',
    );

    if (created.id == null) {
      throw Exception('تعذر إنشاء مجلد النسخ الاحتياطي على Google Drive.');
    }

    return created.id!;
  }

  Future<String> getDatabasePath() async {
    final String databasesPath = await getDatabasesPath();
    return p.join(databasesPath, _dbFileName);
  }

  Future<DriveBackupFile> uploadBackup() async {
    final drive.DriveApi? api = await _getDriveApi(allowInteractiveSignIn: true);
    if (api == null) {
      throw Exception('تم إلغاء تسجيل الدخول بحساب Google.');
    }

    final String dbPath = await getDatabasePath();
    final File dbFile = File(dbPath);
    if (!await dbFile.exists()) {
      throw Exception('ملف قاعدة البيانات المحلي غير موجود: $_dbFileName');
    }

    final String folderId = await _getOrCreateBackupFolderId(api);
    final String timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final String backupName = 'invoice_keeper_$timestamp.db';

    final drive.File metadata = drive.File()
      ..name = backupName
      ..parents = <String>[folderId];

    final drive.Media media = drive.Media(
      dbFile.openRead(),
      await dbFile.length(),
    );

    final drive.File uploaded = await api.files.create(
      metadata,
      uploadMedia: media,
      $fields: 'id, name, modifiedTime, size',
    );

    if (uploaded.id == null) {
      throw Exception('فشل رفع النسخة الاحتياطية إلى Google Drive.');
    }

    return DriveBackupFile(
      id: uploaded.id!,
      name: uploaded.name ?? backupName,
      modifiedTime: uploaded.modifiedTime?.toLocal(),
      sizeBytes: int.tryParse(uploaded.size ?? ''),
    );
  }

  Future<List<DriveBackupFile>> listBackups() async {
    final drive.DriveApi? api =
        await _getDriveApi(allowInteractiveSignIn: false);
    if (api == null) {
      return <DriveBackupFile>[];
    }

    final String folderId = await _getOrCreateBackupFolderId(api);
    final drive.FileList list = await api.files.list(
      q: "'$folderId' in parents and trashed = false",
      spaces: 'drive',
      orderBy: 'modifiedTime desc',
      pageSize: 30,
      $fields: 'files(id, name, modifiedTime, size)',
    );

    final List<drive.File> files = list.files ?? <drive.File>[];
    return files
        .where((drive.File f) => f.id != null)
        .map(
          (drive.File f) => DriveBackupFile(
            id: f.id!,
            name: f.name ?? _dbFileName,
            modifiedTime: f.modifiedTime?.toLocal(),
            sizeBytes: int.tryParse(f.size ?? ''),
          ),
        )
        .toList();
  }

  Future<void> restoreBackup(String fileId) async {
    final drive.DriveApi? api = await _getDriveApi(allowInteractiveSignIn: true);
    if (api == null) {
      throw Exception('تم إلغاء تسجيل الدخول بحساب Google.');
    }

    final Object mediaObj = await api.files.get(
      fileId,
      downloadOptions: drive.DownloadOptions.fullMedia,
    );

    if (mediaObj is! drive.Media) {
      throw Exception('تعذر تنزيل ملف النسخة الاحتياطية من Google Drive.');
    }

    final String dbPath = await getDatabasePath();
    final File tempFile = File('$dbPath.restore_tmp');
    final File dbFile = File(dbPath);
    final File backupBeforeRestore = File('$dbPath.before_restore.bak');

    final IOSink sink = tempFile.openWrite();
    await mediaObj.stream.pipe(sink);
    await sink.flush();
    await sink.close();

    if (!await tempFile.exists() || await tempFile.length() == 0) {
      throw Exception('الملف المنزّل فارغ أو تالف.');
    }

    await DBHelper.instance.closeDatabase();

    if (await dbFile.exists()) {
      await dbFile.copy(backupBeforeRestore.path);
    }

    try {
      await tempFile.copy(dbPath);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      if (await backupBeforeRestore.exists()) {
        await backupBeforeRestore.delete();
      }
    } catch (_) {
      if (await backupBeforeRestore.exists()) {
        await backupBeforeRestore.copy(dbPath);
      }
      rethrow;
    }

    await DBHelper.instance.database;
  }

  Future<void> deleteBackup(String fileId) async {
    final drive.DriveApi? api = await _getDriveApi(allowInteractiveSignIn: true);
    if (api == null) {
      throw Exception('تم إلغاء تسجيل الدخول بحساب Google.');
    }
    await api.files.delete(fileId);
  }
}