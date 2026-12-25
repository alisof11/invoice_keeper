class Trader {
  final int? id;
  final String name;
  final String type; // 'عميل' أو 'مورد'
  final String phone;
  final double balance; // الرصيد الحالي

  Trader({
    this.id,
    required this.name,
    required this.type,
    this.phone = '',
    this.balance = 0.0,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'phone': phone,
      'balance': balance,
    };
  }

  factory Trader.fromMap(Map<String, dynamic> map) {
    return Trader(
      id: map['id'] as int?,
      name: map['name'] as String,
      type: map['type'] as String,
      phone: (map['phone'] ?? '') as String,
      balance: (map['balance'] as num?)?.toDouble() ?? 0.0,
    );
  }
}