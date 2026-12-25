import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/invoice.dart';
import 'app_settings_service.dart';

class PdfService {
  static final PdfColor _primaryColor = PdfColor.fromHex('#1E3A8A');
  static final PdfColor _primaryTint = PdfColor.fromHex('#EFF6FF');
  static final PdfColor _lightBg = PdfColor.fromHex('#F8FAFC');
  static final PdfColor _zebraBg = PdfColor.fromHex('#F1F5F9');
  static final PdfColor _borderColor = PdfColor.fromHex('#CBD5E1');
  static final PdfColor _textDark = PdfColor.fromHex('#0F172A');
  static final PdfColor _textMuted = PdfColor.fromHex('#475569');
  static final PdfColor _successColor = PdfColor.fromHex('#15803D');
  static final PdfColor _dangerColor = PdfColor.fromHex('#B91C1C');

  static String _formatAmount(double value) {
    if (value.abs() < 0.0001) return '0';
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  static Future<pw.Font> _loadFont(String assetPath) async {
    final data = await rootBundle.load(assetPath);
    return pw.Font.ttf(data);
  }

  static Future<Uint8List> buildInvoicePdf({
    required Invoice invoice,
    required List<InvoiceItem> items,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final settings = AppSettingsService.instance;

    final shopName = (prefs.getString('shop_name') ?? '').trim();
    final shopPhone = (prefs.getString('shop_phone') ?? '').trim();
    final shopAddress = (prefs.getString('shop_address') ?? '').trim();
    final shopFooter = (prefs.getString('shop_footer') ?? '').trim();
    final logoPath = (prefs.getString('shop_logo_path') ?? '').trim();
    final savedCurrency = (prefs.getString('currency') ?? '\$').trim();
    final currency = savedCurrency.isEmpty ? '\$' : savedCurrency;

    final showSyp =
        settings.shouldShowSypEquivalent && settings.showSypInPrint;
    final showSignature = settings.showSignatureInPdf;

    final regularFont = await _loadFont('assets/fonts/Cairo-Regular.ttf');
    final boldFont = await _loadFont('assets/fonts/Cairo-Bold.ttf');

    pw.MemoryImage? logoImage;
    if (logoPath.isNotEmpty) {
      final file = File(logoPath);
      if (file.existsSync()) {
        logoImage = pw.MemoryImage(await file.readAsBytes());
      }
    }

    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(
        base: regularFont,
        bold: boldFont,
      ),
    );

    final netTotal = invoice.total - invoice.discount;
    final invoiceTitle =
        invoice.traderType == 'مورد' ? 'فاتورة مورد' : 'فاتورة عميل';

    final summaryBox = pw.Container(
      width: 225,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        color: _lightBg,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: _primaryColor, width: 1.0),
      ),
      child: pw.Column(
        children: [
          _summaryRow(
            'المجموع:',
            '${_formatAmount(invoice.total)} $currency',
            regularFont,
            boldFont,
            subValue: showSyp
                ? '≈ ${settings.formatSypEquivalent(invoice.total)}'
                : null,
          ),
          if (invoice.discount > 0.0001) ...[
            pw.SizedBox(height: 4),
            _summaryRow(
              'الخصم:',
              '${_formatAmount(invoice.discount)} $currency',
              regularFont,
              boldFont,
            ),
            pw.SizedBox(height: 4),
            _summaryRow(
              'الصافي:',
              '${_formatAmount(netTotal)} $currency',
              boldFont,
              boldFont,
              valueColor: _primaryColor,
              subValue: showSyp
                  ? '≈ ${settings.formatSypEquivalent(netTotal)}'
                  : null,
            ),
          ],
          pw.Divider(color: _borderColor, height: 10),
          _summaryRow(
            'المدفوع:',
            '${_formatAmount(invoice.paid)} $currency',
            regularFont,
            boldFont,
            valueColor: _successColor,
            subValue: (showSyp && invoice.paid > 0.0001)
                ? '≈ ${settings.formatSypEquivalent(invoice.paid)}'
                : null,
          ),
          pw.SizedBox(height: 4),
          _summaryRow(
            'المتبقي:',
            '${_formatAmount(invoice.remaining)} $currency',
            boldFont,
            boldFont,
            valueColor:
                invoice.remaining > 0.0001 ? _dangerColor : _textMuted,
            subValue: (showSyp && invoice.remaining > 0.0001)
                ? '≈ ${settings.formatSypEquivalent(invoice.remaining)}'
                : null,
          ),
        ],
      ),
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(22, 22, 22, 24),
        textDirection: pw.TextDirection.rtl,
        footer: (context) => pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            pw.Divider(color: _borderColor, thickness: 0.8),
            pw.SizedBox(height: 4),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(
                  child: pw.Text(
                    shopFooter.isNotEmpty
                        ? shopFooter
                        : 'شكراً لتعاملكم معنا',
                    style: pw.TextStyle(
                      font: regularFont,
                      fontSize: 9.5,
                      color: _textMuted,
                    ),
                  ),
                ),
                pw.SizedBox(width: 10),
                pw.Text(
                  'صفحة ${context.pageNumber} من ${context.pagesCount}',
                  style: pw.TextStyle(
                    font: regularFont,
                    fontSize: 9,
                    color: _textMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
        build: (context) => [
          // ==================== إطار الدفتر العلوي: الشعار والترويسة ====================
          pw.Container(
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _primaryColor, width: 1.3),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                // 1. معلومات المتجر والشعار
                pw.Container(
                  padding: const pw.EdgeInsets.all(12),
                  decoration: pw.BoxDecoration(
                    color: _lightBg,
                    borderRadius: const pw.BorderRadius.vertical(
                      top: pw.Radius.circular(7),
                    ),
                  ),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              shopName.isNotEmpty
                                  ? shopName
                                  : 'حفظ الفواتير والحسابات',
                              style: pw.TextStyle(
                                font: boldFont,
                                fontSize: 18,
                                color: _primaryColor,
                              ),
                            ),
                            if (shopPhone.isNotEmpty) ...[
                              pw.SizedBox(height: 3),
                              pw.Text(
                                'هاتف: $shopPhone',
                                style: pw.TextStyle(
                                  fontSize: 10,
                                  color: _textMuted,
                                ),
                              ),
                            ],
                            if (shopAddress.isNotEmpty) ...[
                              pw.SizedBox(height: 2),
                              pw.Text(
                                'العنوان: $shopAddress',
                                style: pw.TextStyle(
                                  fontSize: 10,
                                  color: _textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (logoImage != null) ...[
                        pw.SizedBox(width: 12),
                        pw.Container(
                          width: 66,
                          height: 66,
                          decoration: pw.BoxDecoration(
                            color: PdfColors.white,
                            borderRadius: pw.BorderRadius.circular(8),
                            border: pw.Border.all(
                              color: _borderColor,
                              width: 0.8,
                            ),
                          ),
                          padding: const pw.EdgeInsets.all(4),
                          child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                        ),
                      ],
                    ],
                  ),
                ),

                // 2. شريط عنوان الفاتورة (مثل ترويسة الدفتر)
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  color: _primaryColor,
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        '$invoiceTitle  #${invoice.id ?? ''}',
                        style: pw.TextStyle(
                          font: boldFont,
                          fontSize: 13.5,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.Text(
                        'التاريخ: ${invoice.date}',
                        style: pw.TextStyle(
                          font: boldFont,
                          fontSize: 10.5,
                          color: PdfColors.white,
                        ),
                      ),
                    ],
                  ),
                ),

                // 3. سطر بيانات الجهة وطريقة الدفع
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  color: PdfColors.white,
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          '${invoice.traderType}: ${invoice.traderName}',
                          style: pw.TextStyle(
                            font: boldFont,
                            fontSize: 11.5,
                            color: _textDark,
                          ),
                        ),
                      ),
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: pw.BoxDecoration(
                          color: _primaryTint,
                          borderRadius: pw.BorderRadius.circular(4),
                          border: pw.Border.all(
                            color: _borderColor,
                            width: 0.6,
                          ),
                        ),
                        child: pw.Text(
                          'الدفع: ${invoice.paymentType}  •  البنود: ${items.length}',
                          style: pw.TextStyle(
                            font: boldFont,
                            fontSize: 10,
                            color: _primaryColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          pw.SizedBox(height: 12),

          // ==================== جدول الدفتر المسطّر ====================
          pw.Table(
            border: pw.TableBorder.all(color: _borderColor, width: 0.8),
            columnWidths: const {
              0: pw.FlexColumnWidth(2.3),
              1: pw.FlexColumnWidth(1.6),
              2: pw.FlexColumnWidth(1.3),
              3: pw.FlexColumnWidth(4.0),
              4: pw.FlexColumnWidth(0.8),
            },
            children: [
              // رأس الجدول (مرتب من اليسار لليمين لتوافق حزمة pdf مع RTL)
              pw.TableRow(
                decoration: pw.BoxDecoration(color: _primaryTint),
                children: [
                  _tableCell('الإجمالي', boldFont, isHeader: true),
                  _tableCell('السعر', boldFont, isHeader: true),
                  _tableCell('الكمية', boldFont, isHeader: true),
                  _tableCell(
                    'الصنف / البيان',
                    boldFont,
                    isHeader: true,
                    align: pw.TextAlign.right,
                  ),
                  _tableCell('#', boldFont, isHeader: true),
                ],
              ),
              ...List.generate(items.length, (index) {
                final item = items[index];
                return pw.TableRow(
                  decoration: pw.BoxDecoration(
                    color: index.isOdd ? _zebraBg : PdfColors.white,
                  ),
                  children: [
                    _tableCell(
                      '${_formatAmount(item.subtotal)} $currency',
                      boldFont,
                    ),
                    _tableCell(_formatAmount(item.price), regularFont),
                    _tableCell(_formatAmount(item.qty), boldFont),
                    _tableCell(
                      item.itemName,
                      regularFont,
                      align: pw.TextAlign.right,
                    ),
                    _tableCell('${index + 1}', regularFont),
                  ],
                );
              }),
            ],
          ),

          pw.SizedBox(height: 14),

          // ==================== الملخص المالي وخانة التوقيع ====================
          if (showSignature)
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                // خانة التوقيع والختم (يمين الصفحة في RTL)
                pw.Expanded(
                  child: pw.Container(
                    margin: const pw.EdgeInsets.only(left: 16),
                    padding: const pw.EdgeInsets.all(10),
                    decoration: pw.BoxDecoration(
                      color: _lightBg,
                      borderRadius: pw.BorderRadius.circular(8),
                      border: pw.Border.all(color: _borderColor, width: 0.7),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'ملاحظات / التوقيع والختم:',
                          style: pw.TextStyle(
                            font: boldFont,
                            fontSize: 10,
                            color: _primaryColor,
                          ),
                        ),
                        pw.SizedBox(height: 36),
                        pw.Row(
                          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Text(
                              'المستلم: ....................',
                              style: pw.TextStyle(
                                fontSize: 9.5,
                                color: _textMuted,
                              ),
                            ),
                            pw.Text(
                              'المحاسب: ....................',
                              style: pw.TextStyle(
                                fontSize: 9.5,
                                color: _textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                summaryBox,
              ],
            )
          else
            pw.Align(
              alignment: pw.Alignment.centerLeft,
              child: summaryBox,
            ),
        ],
      ),
    );

    return pdf.save();
  }

  static pw.Widget _tableCell(
    String text,
    pw.Font font, {
    bool isHeader = false,
    pw.TextAlign align = pw.TextAlign.center,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6.5),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          font: font,
          fontSize: isHeader ? 10.5 : 10,
          color: isHeader ? _primaryColor : _textDark,
        ),
      ),
    );
  }

  static pw.Widget _summaryRow(
    String label,
    String value,
    pw.Font labelFont,
    pw.Font valueFont, {
    PdfColor? valueColor,
    String? subValue,
  }) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(
            font: labelFont,
            fontSize: 10.5,
            color: _textDark,
          ),
        ),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text(
              value,
              style: pw.TextStyle(
                font: valueFont,
                fontSize: 11,
                color: valueColor ?? _textDark,
              ),
            ),
            if (subValue != null)
              pw.Text(
                subValue,
                style: pw.TextStyle(
                  font: labelFont,
                  fontSize: 8.5,
                  color: _textMuted,
                ),
              ),
          ],
        ),
      ],
    );
  }

  static Future<void> shareInvoicePdf({
    required Invoice invoice,
    required List<InvoiceItem> items,
  }) async {
    final bytes = await buildInvoicePdf(invoice: invoice, items: items);
    final fileName = 'invoice_${invoice.id ?? 'new'}.pdf';
    await Printing.sharePdf(bytes: bytes, filename: fileName);
  }

  static Future<void> printInvoicePdf({
    required Invoice invoice,
    required List<InvoiceItem> items,
  }) async {
    final bytes = await buildInvoicePdf(invoice: invoice, items: items);
    await Printing.layoutPdf(
      name: 'فاتورة #${invoice.id ?? ''}',
      onLayout: (_) async => bytes,
    );
  }
}