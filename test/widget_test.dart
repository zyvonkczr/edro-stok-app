import 'package:flutter_test/flutter_test.dart';
import 'package:edro_stok_app/main.dart';

void main() {
  testWidgets('Menampilkan halaman login Edro Stok', (WidgetTester tester) async {
    await tester.pumpWidget(const EdroStokApp());

    expect(find.text('EDRO STOK'), findsOneWidget);
    expect(find.text('Masuk'), findsOneWidget);
  });
}