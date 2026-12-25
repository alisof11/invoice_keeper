import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/invoice.dart';
import '../models/item.dart';
import '../models/trader.dart';

class ItemMovement {
  final int invoiceId;
  final String itemName;
  final double qty;
  final double price;
  final double subtotal;
  final String traderName;
  final String traderType;
  final String date;
  final String paymentType;

  ItemMovement({
    required this.invoiceId,
    required this.itemName,
    required this.qty,
    required this.price,
    required this.subtotal,
    required this.traderName,
    required this.traderType,
    required this.date,
    required this.paymentType,
  });

  factory ItemMovement.fromMap(Map<String, Object?> map) {
    return ItemMovement(
      invoiceId: (map['invoice_id'] as int?) ?? 0,
      itemName: (map['item_name'] ?? '').toString(),
      qty: (map['qty'] as num?)?.toDouble() ?? 0.0,
      price: (map['price'] as num?)?.toDouble() ?? 0.0,
      subtotal: (map['subtotal'] as num?)?.toDouble() ?? 0.0,
      traderName: (map['trader_name'] ?? '').toString(),
      traderType: (map['trader_type'] ?? '').toString(),
      date: (map['date'] ?? '').toString(),
      paymentType: (map['payment_type'] ?? '').toString(),
    );
  }
}

class DBHelper {
  static final DBHelper instance = DBHelper._init();
  static Database? _database;

  /// مُشعِر تحديث مركزي: يزداد مع كل تغيير في قاعدة البيانات لتحديث كل الشاشات تلقائياً
  final ValueNotifier<int> dataVersion = ValueNotifier<int>(0);

  void notifyDataChanged() {
    dataVersion.value++;
  }

  DBHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('invoice_keeper.db');
    return _database!;
  }

  Future<void> closeDatabase() async {
    final db = _database;
    if (db != null && db.isOpen) {
      await db.close();
      _database = null;
    }
  }

  /// إعادة ضبط المصنع لقاعدة البيانات المحلية (لا تؤثر على النسخ الاحتياطية على Google Drive)
  Future<void> factoryReset() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'invoice_keeper.db');
    await closeDatabase();
    await deleteDatabase(path);
    _database = await _initDB('invoice_keeper.db');
    notifyDataChanged();
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 1,
      onCreate: _createDB,
    );
  }

  Future<void> _createDB(Database db, int version) async {
    // 1. جدول العملاء والموردين
    await db.execute('''
      CREATE TABLE traders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        phone TEXT DEFAULT '',
        balance REAL DEFAULT 0.0
      )
    ''');

    // 2. جدول الأصناف
    await db.execute('''
      CREATE TABLE items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        last_price REAL DEFAULT 0.0
      )
    ''');

    // 3. جدول الفواتير
    await db.execute('''
      CREATE TABLE invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        trader_id INTEGER NOT NULL,
        trader_name TEXT NOT NULL,
        trader_type TEXT NOT NULL,
        date TEXT NOT NULL,
        total REAL NOT NULL,
        discount REAL DEFAULT 0.0,
        paid REAL NOT NULL,
        remaining REAL NOT NULL,
        payment_type TEXT NOT NULL
      )
    ''');

    // 4. جدول بنود الفاتورة
    await db.execute('''
      CREATE TABLE invoice_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        item_name TEXT NOT NULL,
        qty REAL NOT NULL,
        price REAL NOT NULL,
        subtotal REAL NOT NULL
      )
    ''');

    // 5. جدول التحصيل والمديونية
    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        trader_id INTEGER NOT NULL,
        trader_name TEXT NOT NULL,
        trader_type TEXT NOT NULL,
        amount REAL NOT NULL,
        type TEXT NOT NULL,
        date TEXT NOT NULL,
        note TEXT DEFAULT ''
      )
    ''');
  }

  // ==================== دوال التجار ====================
  Future<int> insertTrader(Trader trader) async {
    final db = await instance.database;
    final id = await db.insert('traders', trader.toMap());
    notifyDataChanged();
    return id;
  }

  Future<int> updateTrader(Trader trader) async {
    final db = await instance.database;
    final count = await db.update(
      'traders',
      {
        'name': trader.name,
        'type': trader.type,
        'phone': trader.phone,
        'balance': trader.balance,
      },
      where: 'id = ?',
      whereArgs: [trader.id],
    );
    notifyDataChanged();
    return count;
  }

  Future<int> deleteTrader(int traderId) async {
    final db = await instance.database;
    final count = await db.delete(
      'traders',
      where: 'id = ?',
      whereArgs: [traderId],
    );
    notifyDataChanged();
    return count;
  }

  Future<Trader?> getTraderById(int traderId) async {
    final db = await instance.database;
    final result = await db.query(
      'traders',
      where: 'id = ?',
      whereArgs: [traderId],
      limit: 1,
    );
    if (result.isNotEmpty) {
      return Trader.fromMap(result.first);
    }
    return null;
  }

  Future<List<Trader>> getAllTraders({String? type, String? query}) async {
    final db = await instance.database;
    String whereClause = '1 = 1';
    final List<dynamic> whereArgs = [];

    if (type != null && type != 'الكل') {
      whereClause += ' AND type = ?';
      whereArgs.add(type);
    }
    if (query != null && query.trim().isNotEmpty) {
      whereClause += ' AND (name LIKE ? OR phone LIKE ?)';
      whereArgs.add('%${query.trim()}%');
      whereArgs.add('%${query.trim()}%');
    }

    final result = await db.query(
      'traders',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'name ASC',
    );
    return result.map((map) => Trader.fromMap(map)).toList();
  }

  Future<Trader?> getTraderByNameAndType(String name, String type) async {
    final db = await instance.database;
    final result = await db.query(
      'traders',
      where: 'name = ? AND type = ?',
      whereArgs: [name.trim(), type],
      limit: 1,
    );
    if (result.isNotEmpty) {
      return Trader.fromMap(result.first);
    }
    return null;
  }

  Future<int> updateTraderBalance(int traderId, double newBalance) async {
    final db = await instance.database;
    final count = await db.update(
      'traders',
      {'balance': newBalance},
      where: 'id = ?',
      whereArgs: [traderId],
    );
    notifyDataChanged();
    return count;
  }

  // ==================== دوال الأصناف ====================
  Future<int> insertItem(ItemModel item) async {
    final db = await instance.database;
    final id = await db.insert('items', {
      'name': item.name.trim(),
      'last_price': item.lastPrice,
    });
    notifyDataChanged();
    return id;
  }

  Future<int> updateItem(ItemModel item) async {
    final db = await instance.database;
    final count = await db.update(
      'items',
      {
        'name': item.name.trim(),
        'last_price': item.lastPrice,
      },
      where: 'id = ?',
      whereArgs: [item.id],
    );
    notifyDataChanged();
    return count;
  }

  Future<int> deleteItem(int itemId) async {
    final db = await instance.database;
    final count = await db.delete(
      'items',
      where: 'id = ?',
      whereArgs: [itemId],
    );
    notifyDataChanged();
    return count;
  }

  Future<ItemModel?> getItemByName(String name) async {
    final db = await instance.database;
    final result = await db.query(
      'items',
      where: 'name = ?',
      whereArgs: [name.trim()],
      limit: 1,
    );
    if (result.isNotEmpty) {
      return ItemModel.fromMap(result.first);
    }
    return null;
  }

  Future<void> upsertItem(String name, double price) async {
    final db = await instance.database;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    final existing = await db.query(
      'items',
      where: 'name = ?',
      whereArgs: [trimmed],
      limit: 1,
    );

    if (existing.isEmpty) {
      await db.insert('items', {'name': trimmed, 'last_price': price});
    } else {
      await db.update(
        'items',
        {'last_price': price},
        where: 'name = ?',
        whereArgs: [trimmed],
      );
    }
    notifyDataChanged();
  }

  Future<List<ItemModel>> getAllItems({String? query}) async {
    final db = await instance.database;
    if (query != null && query.trim().isNotEmpty) {
      final result = await db.query(
        'items',
        where: 'name LIKE ?',
        whereArgs: ['%${query.trim()}%'],
        orderBy: 'name ASC',
      );
      return result.map((map) => ItemModel.fromMap(map)).toList();
    }
    final result = await db.query('items', orderBy: 'name ASC');
    return result.map((map) => ItemModel.fromMap(map)).toList();
  }

  // ==================== دوال الفواتير ====================
  Future<int> saveFullInvoice(
    Invoice invoice,
    List<InvoiceItem> items, {
    bool recordDebt = false,
  }) async {
    final db = await instance.database;
    final invoiceId = await db.transaction((txn) async {
      final id = await txn.insert('invoices', invoice.toMap());
      for (final item in items) {
        await txn.insert('invoice_items', {
          'invoice_id': id,
          'item_name': item.itemName,
          'qty': item.qty,
          'price': item.price,
          'subtotal': item.subtotal,
        });
      }

      if (recordDebt && invoice.remaining > 0.0001) {
        final traderRows = await txn.query(
          'traders',
          where: 'id = ?',
          whereArgs: [invoice.traderId],
          limit: 1,
        );
        if (traderRows.isNotEmpty) {
          final currentBalance =
              (traderRows.first['balance'] as num?)?.toDouble() ?? 0.0;
          await txn.update(
            'traders',
            {'balance': currentBalance + invoice.remaining},
            where: 'id = ?',
            whereArgs: [invoice.traderId],
          );
        }

        await txn.insert('transactions', {
          'trader_id': invoice.traderId,
          'trader_name': invoice.traderName,
          'trader_type': invoice.traderType,
          'amount': invoice.remaining,
          'type': 'مديونية',
          'date': invoice.date,
          'note': 'فاتورة آجل رقم #$id',
        });
      }

      return id;
    });
    notifyDataChanged();
    return invoiceId;
  }

  Future<Invoice?> getInvoiceById(int invoiceId) async {
    final db = await instance.database;
    final result = await db.query(
      'invoices',
      where: 'id = ?',
      whereArgs: [invoiceId],
      limit: 1,
    );
    if (result.isNotEmpty) {
      return Invoice.fromMap(result.first);
    }
    return null;
  }

  Future<List<Invoice>> getInvoices({
    String? traderType,
    int? traderId,
  }) async {
    final db = await instance.database;
    String whereClause = '1 = 1';
    final List<dynamic> whereArgs = [];

    if (traderType != null && traderType != 'الكل') {
      whereClause += ' AND trader_type = ?';
      whereArgs.add(traderType);
    }
    if (traderId != null) {
      whereClause += ' AND trader_id = ?';
      whereArgs.add(traderId);
    }

    final result = await db.query(
      'invoices',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'id DESC',
    );
    return result.map((map) => Invoice.fromMap(map)).toList();
  }

  Future<List<Invoice>> getUnpaidInvoices({
    String? traderType,
    int? traderId,
  }) async {
    final db = await instance.database;
    String whereClause = 'remaining > 0.0001';
    final List<dynamic> whereArgs = [];

    if (traderType != null && traderType != 'الكل') {
      whereClause += ' AND trader_type = ?';
      whereArgs.add(traderType);
    }
    if (traderId != null) {
      whereClause += ' AND trader_id = ?';
      whereArgs.add(traderId);
    }

    final result = await db.query(
      'invoices',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'id DESC',
    );
    return result.map((map) => Invoice.fromMap(map)).toList();
  }

  Future<List<InvoiceItem>> getInvoiceItems(int invoiceId) async {
    final db = await instance.database;
    final result = await db.query(
      'invoice_items',
      where: 'invoice_id = ?',
      whereArgs: [invoiceId],
      orderBy: 'id ASC',
    );
    return result.map((map) => InvoiceItem.fromMap(map)).toList();
  }

  Future<List<ItemMovement>> searchInvoiceItems({
    String? query,
    String? traderType,
    String? fromDate,
    String? toDate,
  }) async {
    final db = await instance.database;
    String sql = '''
      SELECT
        ii.id,
        ii.invoice_id,
        ii.item_name,
        ii.qty,
        ii.price,
        ii.subtotal,
        inv.trader_name,
        inv.trader_type,
        inv.date,
        inv.payment_type
      FROM invoice_items ii
      INNER JOIN invoices inv ON ii.invoice_id = inv.id
      WHERE 1 = 1
    ''';
    final List<dynamic> args = [];

    if (query != null && query.trim().isNotEmpty) {
      sql += ' AND (ii.item_name LIKE ? OR inv.trader_name LIKE ?)';
      args.add('%${query.trim()}%');
      args.add('%${query.trim()}%');
    }
    if (traderType != null && traderType != 'الكل') {
      sql += ' AND inv.trader_type = ?';
      args.add(traderType);
    }
    if (fromDate != null && fromDate.isNotEmpty) {
      sql += ' AND inv.date >= ?';
      args.add(fromDate);
    }
    if (toDate != null && toDate.isNotEmpty) {
      sql += ' AND inv.date <= ?';
      args.add(toDate);
    }

    sql += ' ORDER BY inv.id DESC, ii.id DESC';
    final result = await db.rawQuery(sql, args);
    return result.map((row) => ItemMovement.fromMap(row)).toList();
  }

  Future<void> deleteInvoice(int invoiceId) async {
    final db = await instance.database;
    await db.transaction((txn) async {
      final invRows = await txn.query(
        'invoices',
        where: 'id = ?',
        whereArgs: [invoiceId],
        limit: 1,
      );

      if (invRows.isNotEmpty) {
        final traderId = (invRows.first['trader_id'] as int?) ?? 0;
        final remaining =
            (invRows.first['remaining'] as num?)?.toDouble() ?? 0.0;

        if (traderId > 0 && remaining > 0.0001) {
          final traderRows = await txn.query(
            'traders',
            where: 'id = ?',
            whereArgs: [traderId],
            limit: 1,
          );
          if (traderRows.isNotEmpty) {
            final currentBalance =
                (traderRows.first['balance'] as num?)?.toDouble() ?? 0.0;
            final rawNext = currentBalance - remaining;
            final nextBalance = rawNext.abs() < 0.0001 ? 0.0 : rawNext;
            await txn.update(
              'traders',
              {'balance': nextBalance},
              where: 'id = ?',
              whereArgs: [traderId],
            );
          }
        }
      }

      await txn.delete(
        'invoice_items',
        where: 'invoice_id = ?',
        whereArgs: [invoiceId],
      );
      await txn.delete(
        'invoices',
        where: 'id = ?',
        whereArgs: [invoiceId],
      );
    });
    notifyDataChanged();
  }

  // ==================== دوال التحصيل والمديونية ====================
  Future<int> insertTransaction(TransactionModel tx) async {
    final db = await instance.database;
    final id = await db.insert('transactions', tx.toMap());
    notifyDataChanged();
    return id;
  }

  Future<void> recordTransactionAndUpdateBalance({
    required TransactionModel tx,
    required double newBalance,
  }) async {
    final db = await instance.database;
    await db.transaction((txn) async {
      await txn.insert('transactions', tx.toMap());
      await txn.update(
        'traders',
        {'balance': newBalance},
        where: 'id = ?',
        whereArgs: [tx.traderId],
      );
    });
    notifyDataChanged();
  }

  Future<double> settleInvoicePayment({
    required int invoiceId,
    required double amount,
    required String date,
    String note = '',
  }) async {
    final db = await instance.database;
    final settled = await db.transaction((txn) async {
      final invRows = await txn.query(
        'invoices',
        where: 'id = ?',
        whereArgs: [invoiceId],
        limit: 1,
      );
      if (invRows.isEmpty) {
        throw Exception('الفاتورة غير موجودة');
      }

      final inv = invRows.first;
      final currentRemaining = (inv['remaining'] as num?)?.toDouble() ?? 0.0;
      final currentPaid = (inv['paid'] as num?)?.toDouble() ?? 0.0;
      final traderId = (inv['trader_id'] as int?) ?? 0;
      final traderName = (inv['trader_name'] ?? '').toString();
      final traderType = (inv['trader_type'] ?? '').toString();

      if (currentRemaining <= 0.0001) {
        throw Exception('هذه الفاتورة مسددة بالكامل بالفعل');
      }

      final actualAmount =
          amount > currentRemaining ? currentRemaining : amount;
      if (actualAmount <= 0) {
        throw Exception('المبلغ يجب أن يكون أكبر من الصفر');
      }

      final newPaid = currentPaid + actualAmount;
      final rawRemaining = currentRemaining - actualAmount;
      final newRemaining = rawRemaining < 0.0001 ? 0.0 : rawRemaining;

      await txn.update(
        'invoices',
        {
          'paid': newPaid,
          'remaining': newRemaining,
        },
        where: 'id = ?',
        whereArgs: [invoiceId],
      );

      final traderRows = await txn.query(
        'traders',
        where: 'id = ?',
        whereArgs: [traderId],
        limit: 1,
      );
      if (traderRows.isNotEmpty) {
        final currentBalance =
            (traderRows.first['balance'] as num?)?.toDouble() ?? 0.0;
        final rawBalance = currentBalance - actualAmount;
        final newBalance = rawBalance.abs() < 0.0001 ? 0.0 : rawBalance;
        await txn.update(
          'traders',
          {'balance': newBalance},
          where: 'id = ?',
          whereArgs: [traderId],
        );
      }

      final trimmedNote = note.trim();
      final finalNote = trimmedNote.isEmpty
          ? 'سداد فاتورة #$invoiceId'
          : 'سداد فاتورة #$invoiceId - $trimmedNote';

      await txn.insert('transactions', {
        'trader_id': traderId,
        'trader_name': traderName,
        'trader_type': traderType,
        'amount': actualAmount,
        'type': 'تحصيل',
        'date': date,
        'note': finalNote,
      });

      return actualAmount;
    });
    notifyDataChanged();
    return settled;
  }

  Future<List<TransactionModel>> getTransactions({
    String? traderType,
    int? traderId,
  }) async {
    final db = await instance.database;
    String whereClause = '1 = 1';
    final List<dynamic> whereArgs = [];

    if (traderType != null && traderType != 'الكل') {
      whereClause += ' AND trader_type = ?';
      whereArgs.add(traderType);
    }
    if (traderId != null) {
      whereClause += ' AND trader_id = ?';
      whereArgs.add(traderId);
    }

    final result = await db.query(
      'transactions',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'id DESC',
    );
    return result.map((map) => TransactionModel.fromMap(map)).toList();
  }
}