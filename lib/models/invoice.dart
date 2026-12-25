class Invoice {
  final int? id;
  final int traderId;
  final String traderName;
  final String traderType; // 'عميل' أو 'مورد'
  final String date;
  final double total;
  final double discount;
  final double paid;
  final double remaining;
  final String paymentType; // 'نقدي' أو 'آجل'

  Invoice({
    this.id,
    required this.traderId,
    required this.traderName,
    required this.traderType,
    required this.date,
    required this.total,
    this.discount = 0.0,
    required this.paid,
    required this.remaining,
    required this.paymentType,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'trader_id': traderId,
      'trader_name': traderName,
      'trader_type': traderType,
      'date': date,
      'total': total,
      'discount': discount,
      'paid': paid,
      'remaining': remaining,
      'payment_type': paymentType,
    };
  }

  factory Invoice.fromMap(Map<String, dynamic> map) {
    return Invoice(
      id: map['id'] as int?,
      traderId: map['trader_id'] as int,
      traderName: map['trader_name'] as String,
      traderType: map['trader_type'] as String,
      date: map['date'] as String,
      total: (map['total'] as num).toDouble(),
      discount: (map['discount'] as num?)?.toDouble() ?? 0.0,
      paid: (map['paid'] as num).toDouble(),
      remaining: (map['remaining'] as num).toDouble(),
      paymentType: map['payment_type'] as String,
    );
  }
}

class InvoiceItem {
  final int? id;
  final int? invoiceId;
  final String itemName;
  final double qty;
  final double price;
  final double subtotal;

  InvoiceItem({
    this.id,
    this.invoiceId,
    required this.itemName,
    required this.qty,
    required this.price,
    required this.subtotal,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'invoice_id': invoiceId,
      'item_name': itemName,
      'qty': qty,
      'price': price,
      'subtotal': subtotal,
    };
  }

  factory InvoiceItem.fromMap(Map<String, dynamic> map) {
    return InvoiceItem(
      id: map['id'] as int?,
      invoiceId: map['invoice_id'] as int?,
      itemName: map['item_name'] as String,
      qty: (map['qty'] as num).toDouble(),
      price: (map['price'] as num).toDouble(),
      subtotal: (map['subtotal'] as num).toDouble(),
    );
  }
}

class TransactionModel {
  final int? id;
  final int traderId;
  final String traderName;
  final String traderType;
  final double amount;
  final String type; // 'تحصيل' (+) أو 'مديونية' (-)
  final String date;
  final String note;

  TransactionModel({
    this.id,
    required this.traderId,
    required this.traderName,
    required this.traderType,
    required this.amount,
    required this.type,
    required this.date,
    this.note = '',
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'trader_id': traderId,
      'trader_name': traderName,
      'trader_type': traderType,
      'amount': amount,
      'type': type,
      'date': date,
      'note': note,
    };
  }

  factory TransactionModel.fromMap(Map<String, dynamic> map) {
    return TransactionModel(
      id: map['id'] as int?,
      traderId: map['trader_id'] as int,
      traderName: map['trader_name'] as String,
      traderType: map['trader_type'] as String,
      amount: (map['amount'] as num).toDouble(),
      type: map['type'] as String,
      date: map['date'] as String,
      note: (map['note'] ?? '') as String,
    );
  }
}