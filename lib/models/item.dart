class ItemModel {
  final int? id;
  final String name;
  final double lastPrice;

  ItemModel({
    this.id,
    required this.name,
    this.lastPrice = 0.0,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'last_price': lastPrice,
    };
  }

  factory ItemModel.fromMap(Map<String, dynamic> map) {
    return ItemModel(
      id: map['id'] as int?,
      name: map['name'] as String,
      lastPrice: (map['last_price'] as num?)?.toDouble() ?? 0.0,
    );
  }
}