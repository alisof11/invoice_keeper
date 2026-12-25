import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/db_helper.dart';
import '../models/invoice.dart';
import 'app_settings_service.dart';

enum ThermalPaperWidth { mm80, mm58 }

class ThermalPrintService {
  static PdfPageFormat paperFormat(ThermalPaperWidth width) {
    final double pageWidth = width == ThermalPaperWidth.mm80
        ? 80 * PdfPageFormat.mm
        : 58 * PdfPageFormat.mm;
    return PdfPageFormat(
      pageWidth,
      double.infinity,
      marginAll: 3.5 * PdfPageFormat.mm,
    );
  }

  static String _fmt(double v) {
    if (v.abs() < 0.0001) return '0';
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  static Future<Uint8List> buildReceiptPdf({
    required Invoice invoice,
    required List<InvoiceItem> items,
    required ThermalPaperWidth paperWidth,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final settings = AppSettingsService.instance;

    final shopName = (prefs.getString('shop_name') ?? 'حفظ الفواتير').trim();
    final shopPhone = (prefs.getString('shop_phone') ?? '').trim();
    final shopAddress = (prefs.getString('shop_address') ?? '').trim();
    final shopFooter = (prefs.getString('shop_footer') ?? '').trim();
    final logoPath = (prefs.getString('shop_logo_path') ?? '').trim();
    final savedCurrency = (prefs.getString('currency') ?? '\$').trim();
    final currency = savedCurrency.isEmpty ? '\$' : savedCurrency;
    final showSyp =
        settings.shouldShowSypEquivalent && settings.showSypInPrint;

    final regularData = await rootBundle.load('assets/fonts/Cairo-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Cairo-Bold.ttf');
    final regularFont = pw.Font.ttf(regularData);
    final boldFont = pw.Font.ttf(boldData);

    pw.MemoryImage? logoImage;
    if (logoPath.isNotEmpty) {
      final file = File(logoPath);
      if (await file.exists()) {
        logoImage = pw.MemoryImage(await file.readAsBytes());
      }
    }

    final bool is80 = paperWidth == ThermalPaperWidth.mm80;
    final double baseFontSize = is80 ? 8.5 : 7.0;
    final netTotal = invoice.total - invoice.discount;
    final invoiceTitle =
        invoice.traderType == 'مورد' ? 'فاتورة مورد' : 'فاتورة عميل';

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: paperFormat(paperWidth),
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // ==================== 1. إطار الترويسة والشعار ====================
              pw.Container(
                padding: const pw.EdgeInsets.all(6),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 0.9),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    if (logoImage != null) ...[
                      pw.Container(
                        width: is80 ? 44 : 34,
                        height: is80 ? 44 : 34,
                        child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                      ),
                      pw.SizedBox(height: 3),
                    ],
                    pw.Text(
                      shopName.isEmpty ? 'حفظ الفواتير' : shopName,
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        font: boldFont,
                        fontSize: baseFontSize + 3.0,
                      ),
                    ),
                    if (shopPhone.isNotEmpty)
                      pw.Text(
                        'هاتف: $shopPhone',
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(fontSize: baseFontSize - 0.5),
                      ),
                    if (shopAddress.isNotEmpty)
                      pw.Text(
                        shopAddress,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(fontSize: baseFontSize - 0.8),
                      ),
                  ],
                ),
              ),

              pw.SizedBox(height: 5),

              // ==================== 2. شريط الفاتورة وبيانات الجهة ====================
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 4,
                ),
                color: PdfColors.black,
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      '$invoiceTitle #${invoice.id ?? ''}',
                      style: pw.TextStyle(
                        font: boldFont,
                        fontSize: baseFontSize,
                        color: PdfColors.white,
                      ),
                    ),
                    pw.Text(
                      invoice.date,
                      style: pw.TextStyle(
                        font: boldFont,
                        fontSize: baseFontSize - 0.5,
                        color: PdfColors.white,
                      ),
                    ),
                  ],
                ),
              ),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 4,
                ),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(
                    left: pw.BorderSide(color: PdfColors.black, width: 0.7),
                    right: pw.BorderSide(color: PdfColors.black, width: 0.7),
                    bottom: pw.BorderSide(color: PdfColors.black, width: 0.7),
                  ),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      '${invoice.traderType}: ${invoice.traderName}',
                      style: pw.TextStyle(
                        font: boldFont,
                        fontSize: baseFontSize,
                      ),
                    ),
                    pw.Text(
                      'الدفع: ${invoice.paymentType}  •  البنود: ${items.length}',
                      style: pw.TextStyle(fontSize: baseFontSize - 0.6),
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 5),

              // ==================== 3. جدول الدفتر المسطّر للأصناف ====================
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.black, width: 0.6),
                columnWidths: const {
                  0: pw.FlexColumnWidth(2.6),
                  1: pw.FlexColumnWidth(1.3),
                  2: pw.FlexColumnWidth(4.1),
                },
                children: [
                  // رأس الجدول (مرتب من اليسار لليمين لتوافق حزمة pdf مع RTL)
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(
                      color: PdfColors.grey200,
                    ),
                    children: [
                      _cell('الإجمالي', boldFont, baseFontSize - 0.6),
                      _cell('الكمية', boldFont, baseFontSize - 0.6),
                      _cell(
                        'الصنف',
                        boldFont,
                        baseFontSize - 0.6,
                        align: pw.TextAlign.right,
                      ),
                    ],
                  ),
                  ...items.map(
                    (item) => pw.TableRow(
                      children: [
                        _cell(
                          '${_fmt(item.subtotal)} $currency',
                          boldFont,
                          baseFontSize - 0.7,
                        ),
                        _cell(
                          _fmt(item.qty),
                          boldFont,
                          baseFontSize - 0.6,
                        ),
                        pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 2.5,
                          ),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                item.itemName,
                                textAlign: pw.TextAlign.right,
                                style: pw.TextStyle(
                                  font: regularFont,
                                  fontSize: baseFontSize - 0.5,
                                ),
                              ),
                              pw.Text(
                                'سعر: ${_fmt(item.price)} $currency',
                                textAlign: pw.TextAlign.right,
                                style: pw.TextStyle(
                                  font: regularFont,
                                  fontSize: baseFontSize - 1.3,
                                  color: PdfColors.grey700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              pw.SizedBox(height: 5),

              // ==================== 4. صندوق ملخص المبالغ ====================
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 5,
                ),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 0.8),
                  borderRadius: pw.BorderRadius.circular(3),
                ),
                child: pw.Column(
                  children: [
                    _totalRow(
                      'المجموع',
                      '${_fmt(invoice.total)} $currency',
                      baseFontSize,
                      boldFont: invoice.discount <= 0.0001 ? boldFont : null,
                      subValue: (showSyp && invoice.discount <= 0.0001)
                          ? '≈ ${settings.formatSypEquivalent(invoice.total)}'
                          : null,
                    ),
                    if (invoice.discount > 0.0001) ...[
                      _totalRow(
                        'الخصم',
                        '${_fmt(invoice.discount)} $currency',
                        baseFontSize - 0.3,
                      ),
                      _totalRow(
                        'الصافي',
                        '${_fmt(netTotal)} $currency',
                        baseFontSize + 0.5,
                        boldFont: boldFont,
                        subValue: showSyp
                            ? '≈ ${settings.formatSypEquivalent(netTotal)}'
                            : null,
                      ),
                    ],
                    pw.Divider(thickness: 0.5, height: 6),
                    _totalRow(
                      'المدفوع',
                      '${_fmt(invoice.paid)} $currency',
                      baseFontSize,
                      subValue: (showSyp && invoice.paid > 0.0001)
                          ? '≈ ${settings.formatSypEquivalent(invoice.paid)}'
                          : null,
                    ),
                    _totalRow(
                      'المتبقي',
                      '${_fmt(invoice.remaining)} $currency',
                      baseFontSize,
                      boldFont: boldFont,
                      subValue: (showSyp && invoice.remaining > 0.0001)
                          ? '≈ ${settings.formatSypEquivalent(invoice.remaining)}'
                          : null,
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 6),

              // ==================== 5. التذييل ====================
              pw.Center(
                child: pw.Text(
                  shopFooter.isNotEmpty ? shopFooter : 'شكراً لتعاملكم معنا',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    font: boldFont,
                    fontSize: baseFontSize - 0.3,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  static pw.Widget _cell(
    String text,
    pw.Font font,
    double size, {
    pw.TextAlign align = pw.TextAlign.center,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(font: font, fontSize: size),
      ),
    );
  }

  static pw.Widget _totalRow(
    String label,
    String value,
    double size, {
    pw.Font? boldFont,
    String? subValue,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(font: boldFont, fontSize: size),
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                value,
                style: pw.TextStyle(font: boldFont, fontSize: size),
              ),
              if (subValue != null)
                pw.Text(
                  subValue,
                  style: pw.TextStyle(fontSize: size - 1.5),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static Future<void> printReceipt({
    required Invoice invoice,
    required List<InvoiceItem> items,
    required ThermalPaperWidth paperWidth,
  }) async {
    final bytes = await buildReceiptPdf(
      invoice: invoice,
      items: items,
      paperWidth: paperWidth,
    );
    await Printing.layoutPdf(
      name: 'receipt_${invoice.id ?? 'new'}.pdf',
      format: paperFormat(paperWidth),
      onLayout: (_) async => bytes,
    );
  }

  static Future<void> shareReceipt({
    required Invoice invoice,
    required List<InvoiceItem> items,
    required ThermalPaperWidth paperWidth,
  }) async {
    final bytes = await buildReceiptPdf(
      invoice: invoice,
      items: items,
      paperWidth: paperWidth,
    );
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'receipt_${invoice.id ?? 'new'}.pdf',
    );
  }

  static Future<List<InvoiceItem>> loadItemsForInvoice(int invoiceId) {
    return DBHelper.instance.getInvoiceItems(invoiceId);
  }
}