import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:sqflite/sqflite.dart';
import '../database/db_helper.dart';

class BackupInfo {
  final String path;
  final String name;
  final int sizeBytes;
  final DateTime modified;

  const BackupInfo({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.modified,
  });
}

class BackupService {
  static const String dbFileName = 'invoice_keeper.db';

  static Future<String> getDatabaseFilePath() async {
    final dbPath = await getDatabasesPath();
    return p.join(dbPath, dbFileName);
  }

  static Future<Directory> getBackupsDirectory() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final backupDir = Directory(p.join(docsDir.path, 'backups'));
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }
    return backupDir;
  }

  static String _timestampName() {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'invoice_keeper_${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}.db';
  }

  /// إنشاء نسخة احتياطية محلية داخل مجلد backups الخاص بالتطبيق
  static Future<File> createLocalBackup() async {
    final dbPath = await getDatabaseFilePath();
    final dbFile = File(dbPath);
    if (!await dbFile.exists()) {
      throw Exception('ملف قاعدة البيانات غير موجود');
    }

    await DBHelper.instance.closeDatabase();

    final backupDir = await getBackupsDirectory();
    final targetPath = p.join(backupDir.path, _timestampName());
    return dbFile.copy(targetPath);
  }

  /// قائمة النسخ الاحتياطية المحلية مرتبة من الأحدث للأقدم
  static Future<List<BackupInfo>> listLocalBackups() async {
    final backupDir = await getBackupsDirectory();
    final entities = await backupDir.list().toList();
    final List<BackupInfo> list = [];

    for (final entity in entities) {
      if (entity is File && entity.path.toLowerCase().endsWith('.db')) {
        final stat = await entity.stat();
        list.add(
          BackupInfo(
            path: entity.path,
            name: p.basename(entity.path),
            sizeBytes: stat.size,
            modified: stat.modified,
          ),
        );
      }
    }

    list.sort((a, b) => b.modified.compareTo(a.modified));
    return list;
  }

  /// مشاركة ملف النسخة الاحتياطية عبر واتساب / درايف / مدير الملفات
  static Future<void> shareBackupFile(File backupFile) async {
    final bytes = await backupFile.readAsBytes();
    await Printing.sharePdf(
      bytes: bytes,
      filename: p.basename(backupFile.path),
    );
  }

  /// استعادة نسخة احتياطية مع أخذ نسخة أمان تلقائية للوضع الحالي
  static Future<void> restoreFromFile(String sourcePath) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw Exception('ملف النسخة الاحتياطية غير موجود');
    }

    final dbPath = await getDatabaseFilePath();
    final dbFile = File(dbPath);

    await DBHelper.instance.closeDatabase();

    if (await dbFile.exists()) {
      final backupDir = await getBackupsDirectory();
      final safetyPath = p.join(
        backupDir.path,
        'before_restore_${DateTime.now().millisecondsSinceEpoch}.db',
      );
      await dbFile.copy(safetyPath);
    }

    await sourceFile.copy(dbPath);
    await DBHelper.instance.database;
  }

  static Future<void> deleteBackupFile(String path) async {
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }
}