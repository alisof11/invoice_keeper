import 'package:flutter/material.dart';

import '../models/invoice.dart';
import '../services/app_settings_service.dart';
import '../theme/app_theme.dart';

String _formatAmount(double value) {
  if (value.abs() < 0.0001) return '0';
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

class InvoiceLedgerSheet extends StatelessWidget {
  final List<InvoiceItem> items;
  final int? selectedIndex;
  final void Function(int index) onSelectRow;

  const InvoiceLedgerSheet({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelectRow,
  });

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;
    final isAr = settings.isArabic;
    final isDark = AppTheme.isDark(context);
    final primaryAccent = isDark ? AppTheme.primaryLight : AppTheme.primary;
    final lineColor = primaryAccent.withValues(alpha: isDark ? 0.55 : 0.65);
    final headerBg = primaryAccent.withValues(alpha: isDark ? 0.28 : 0.14);
    final selectedBg = AppTheme.success.withValues(alpha: isDark ? 0.35 : 0.25);

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.receipt_long_outlined,
                size: 46,
                color: AppTheme.textSecondaryOf(context).withValues(alpha: 0.5),
              ),
              const SizedBox(height: 8),
              Text(
                isAr
                    ? 'أضف الأصناف من الأعلى لتظهر في جدول الفاتورة'
                    : 'Add items above to populate the invoice table',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondaryOf(context),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        // رأس الجدول الثابت
        Container(
          decoration: BoxDecoration(
            color: headerBg,
            border: Border.all(color: lineColor, width: 1.2),
          ),
          child: Table(
            border: TableBorder(
              verticalInside: BorderSide(color: lineColor, width: 1.0),
            ),
            columnWidths: const {
              0: FixedColumnWidth(34),
              1: FlexColumnWidth(3.6),
              2: FlexColumnWidth(1.4),
              3: FlexColumnWidth(1.5),
              4: FlexColumnWidth(1.8),
            },
            children: [
              TableRow(
                children: [
                  _headerCell(context, '#'),
                  _headerCell(context, isAr ? 'الصنف' : 'Item'),
                  _headerCell(context, isAr ? 'الكمية' : 'Qty'),
                  _headerCell(context, isAr ? 'السعر' : 'Price'),
                  _headerCell(context, isAr ? 'الإجمالي' : 'Total'),
                ],
              ),
            ],
          ),
        ),

        // صفوف الجدول القابلة للتمرير
        Expanded(
          child: SingleChildScrollView(
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.surfaceOf(context),
                border: Border(
                  left: BorderSide(color: lineColor, width: 1.2),
                  right: BorderSide(color: lineColor, width: 1.2),
                  bottom: BorderSide(color: lineColor, width: 1.2),
                ),
              ),
              child: Table(
                border: TableBorder(
                  horizontalInside: BorderSide(color: lineColor, width: 0.9),
                  verticalInside: BorderSide(color: lineColor, width: 0.9),
                ),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                columnWidths: const {
                  0: FixedColumnWidth(34),
                  1: FlexColumnWidth(3.6),
                  2: FlexColumnWidth(1.4),
                  3: FlexColumnWidth(1.5),
                  4: FlexColumnWidth(1.8),
                },
                children: List.generate(items.length, (index) {
                  final item = items[index];
                  final isSelected = selectedIndex == index;
                  final isZero = item.qty <= 0.0001;

                  final rowColor = isSelected
                      ? selectedBg
                      : (isZero
                          ? AppTheme.danger.withValues(alpha: 0.1)
                          : (index.isOdd
                              ? AppTheme.backgroundOf(context)
                                  .withValues(alpha: 0.45)
                              : Colors.transparent));

                  final textColor = isSelected
                      ? (isDark ? Colors.white : const Color(0xFF064E3B))
                      : (isZero
                          ? AppTheme.danger
                          : AppTheme.textPrimaryOf(context));

                  return TableRow(
                    decoration: BoxDecoration(color: rowColor),
                    children: [
                      _tappableCell(
                        onTap: () => onSelectRow(index),
                        child: Text(
                          '${index + 1}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                      ),
                      _tappableCell(
                        onTap: () => onSelectRow(index),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 9,
                        ),
                        child: Text(
                          item.itemName,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight:
                                isSelected ? FontWeight.bold : FontWeight.w600,
                            color: textColor,
                          ),
                        ),
                      ),
                      _tappableCell(
                        onTap: () => onSelectRow(index),
                        child: Text(
                          _formatAmount(item.qty),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                      ),
                      _tappableCell(
                        onTap: () => onSelectRow(index),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _formatAmount(item.price),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: textColor,
                            ),
                          ),
                        ),
                      ),
                      _tappableCell(
                        onTap: () => onSelectRow(index),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _formatAmount(item.subtotal),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              color: isSelected ? textColor : primaryAccent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _headerCell(BuildContext context, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPrimaryOf(context),
          ),
        ),
      ),
    );
  }

  Widget _tappableCell({
    required VoidCallback onTap,
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
      horizontal: 4,
      vertical: 10,
    ),
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    );
  }
}