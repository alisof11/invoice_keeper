import 'package:flutter_test/flutter_test.dart';
import 'package:invoice_keeper/main.dart';

void main() {
  testWidgets('InvoiceKeeperApp loads home screen', (WidgetTester tester) async {
    await tester.pumpWidget(const InvoiceKeeperApp());
    expect(find.text('حفظ الفواتير والحسابات'), findsOneWidget);
  });
}