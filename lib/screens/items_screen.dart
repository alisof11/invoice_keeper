import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/db_helper.dart';
import '../models/item.dart';
import '../theme/app_theme.dart';

class ItemsScreen extends StatefulWidget {
  const ItemsScreen({super.key});

  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<ItemModel> _items = [];
  int _totalItemsCount = 0;
  String _currency = '\$';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final prefs = await SharedPreferences.getInstance();
    final savedCurrency = prefs.getString('currency') ?? '\$';
    if (mounted) {
      setState(() {
        _currency = savedCurrency.trim().isEmpty ? '\$' : savedCurrency.trim();
      });
    }
    await _loadItems();
  }

  Future<void> _loadItems() async {
    setState(() => _isLoading = true);

    final allItems = await DBHelper.instance.getAllItems();
    final filteredItems = await DBHelper.instance.getAllItems(
      query: _searchController.text,
    );

    if (!mounted) return;
    setState(() {
      _totalItemsCount = allItems.length;
      _items = filteredItems;
      _isLoading = false;
    });
  }

  String _formatAmount(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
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

  Future<void> _openAddOrEditItemDialog({ItemModel? item}) async {
    final isEdit = item != null;
    final nameController = TextEditingController(text: item?.name ?? '');
    final priceController = TextEditingController(
      text: isEdit ? _formatAmount(item.lastPrice) : '',
    );

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Row(
            children: [
              Icon(
                isEdit ? Icons.edit_rounded : Icons.add_box_rounded,
                color: AppTheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                isEdit ? 'تعديل الصنف' : 'إضافة صنف جديد',
                style: const TextStyle(
                  color: AppTheme.primary,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'اسم الصنف *',
                    prefixIcon: Icon(Icons.inventory_2_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: priceController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'السعر الافتراضي / آخر سعر',
                    prefixIcon: const Icon(Icons.sell_outlined),
                    suffixText: _currency,
                  ),
                ),
              ],
            ),
          ),
          actionsPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.save_rounded, size: 18),
              label: Text(isEdit ? 'حفظ التعديل' : 'إضافة'),
              onPressed: () async {
                final name = nameController.text.trim();
                if (name.isEmpty) {
                  _showSnack('يرجى إدخال اسم الصنف', isError: true);
                  return;
                }

                final price =
                    double.tryParse(priceController.text.trim()) ?? 0.0;
                if (price < 0) {
                  _showSnack('يرجى إدخال سعر صحيح', isError: true);
                  return;
                }

                final existing = await DBHelper.instance.getItemByName(name);
                if (!isEdit && existing != null) {
                  _showSnack('يوجد صنف بنفس الاسم مسبقاً', isError: true);
                  return;
                }
                if (isEdit && existing != null && existing.id != item.id) {
                  _showSnack('يوجد صنف آخر بنفس الاسم مسبقاً', isError: true);
                  return;
                }

                if (!isEdit) {
                  await DBHelper.instance.insertItem(
                    ItemModel(name: name, lastPrice: price),
                  );
                } else {
                  await DBHelper.instance.updateItem(
                    ItemModel(id: item.id, name: name, lastPrice: price),
                  );
                }

                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext);
                }
                await _loadItems();
                _showSnack(
                  isEdit ? 'تم تحديث الصنف بنجاح' : 'تمت إضافة الصنف بنجاح',
                );
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmDeleteItem(ItemModel item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: AppTheme.danger),
              SizedBox(width: 8),
              Text(
                'تأكيد الحذف',
                style: TextStyle(
                  color: AppTheme.danger,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ],
          ),
          content: Text(
            'هل أنت متأكد من حذف الصنف "${item.name}"؟',
            style: const TextStyle(fontSize: 14, color: AppTheme.textPrimary),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حذف'),
            ),
          ],
        );
      },
    );

    if (confirmed == true && item.id != null) {
      await DBHelper.instance.deleteItem(item.id!);
      await _loadItems();
      _showSnack('تم حذف "${item.name}"');
    }
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppTheme.primary, AppTheme.primaryDark],
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(22),
          bottomRight: Radius.circular(22),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Row(
              children: [
                Icon(Icons.inventory_2_rounded,
                    color: Color(0xFF0D9488), size: 22),
                SizedBox(width: 8),
                Text(
                  'إجمالي الأصناف المسجلة',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            Text(
              '$_totalItemsCount',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemCard(ItemModel item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: AppTheme.cardDecoration(),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFF0D9488).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.inventory_2_rounded,
              color: Color(0xFF0D9488),
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'آخر سعر: ${_formatAmount(item.lastPrice)} $_currency',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'تعديل',
            onPressed: () => _openAddOrEditItemDialog(item: item),
            style: IconButton.styleFrom(
              backgroundColor: AppTheme.primary.withValues(alpha: 0.08),
              foregroundColor: AppTheme.primary,
            ),
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'حذف',
            onPressed: () => _confirmDeleteItem(item),
            style: IconButton.styleFrom(
              backgroundColor: AppTheme.danger.withValues(alpha: 0.08),
              foregroundColor: AppTheme.danger,
            ),
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الأصناف'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAddOrEditItemDialog(),
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'إضافة صنف',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: Column(
        children: [
          _buildHeader(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => _loadItems(),
              decoration: InputDecoration(
                hintText: 'بحث عن صنف...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _searchController.clear();
                          _loadItems();
                        },
                      )
                    : null,
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.inventory_2_outlined,
                              size: 64,
                              color: AppTheme.textSecondary
                                  .withValues(alpha: 0.4),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'لا توجد أصناف مسجلة بعد',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'اضغط على "إضافة صنف" لإضافة أول صنف',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        color: AppTheme.primary,
                        onRefresh: _loadItems,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 84),
                          itemCount: _items.length,
                          itemBuilder: (context, index) {
                            return _buildItemCard(_items[index]);
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}