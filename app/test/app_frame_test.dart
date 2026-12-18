import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/ui/design/app_frame.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('on a wide screen the margins dim with a dialog and a tap there closes it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final watch = ModalWatch();
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [watch],
      builder: (context, child) => AppFrame(watch: watch, child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showDialog<void>(context: context, builder: (_) => const AlertDialog(title: Text('Hi'))),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    final scrim = find.byKey(const ValueKey('frame-scrim'));
    expect(scrim, findsNothing);
    // The column is 600 wide in the middle.
    expect(tester.getSize(find.byType(Scaffold)).width, 600);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(scrim, findsNWidgets(2));
    expect(tester.getSize(scrim.first), const Size(300, 800));

    await tester.tapAt(const Offset(50, 400));
    await tester.pumpAndSettle();
    expect(find.text('Hi'), findsNothing);
    expect(scrim, findsNothing);
  });

  testWidgets('a phone-width screen has no margins to dim', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final watch = ModalWatch();
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [watch],
      builder: (context, child) => AppFrame(watch: watch, child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showModalBottomSheet<void>(context: context, builder: (_) => const Text('Sheet')),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Sheet'), findsOneWidget);
    expect(find.byKey(const ValueKey('frame-scrim')), findsNothing);
  });
}
