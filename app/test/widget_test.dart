import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/main.dart';

void main() {
  testWidgets('shell shows tabs and switches between them', (tester) async {
    await tester.pumpWidget(const LilDipperApp());

    expect(find.text('Today: coming soon'), findsOneWidget);

    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();

    expect(find.text('Calendar: coming soon'), findsOneWidget);
  });
}
