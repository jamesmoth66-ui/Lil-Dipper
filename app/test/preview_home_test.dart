import 'package:flutter_test/flutter_test.dart';
import 'package:lil_dipper/domain/cycle_phase.dart';
import 'package:lil_dipper/ui/design/preview_home.dart';
import 'package:lil_dipper/ui/design/tokens.dart';
import 'package:lil_dipper/ui/willow/willow_view.dart';
import 'package:material_ui/material_ui.dart';

Widget app({double scale = 1}) => Builder(
      builder: (context) => MediaQuery(
        // Reduced motion stops the willow's ticker so the test can settle.
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: true, textScaler: TextScaler.linear(scale)),
        child: MaterialApp(theme: ldTheme(Brightness.light), home: const PreviewHome()),
      ),
    );

void main() {
  testWidgets('preview home shows cycle, moon and cards; moon sheet opens', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.byType(WillowView), findsOneWidget);
    expect(find.text('Ovulation phase · Estimated'), findsOneWidget);
    expect(find.text('SPIRITUAL'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.nightlight_round));
    await tester.pumpAndSettle();
    expect(find.textContaining('traditional interpretation'), findsOneWidget);
  });

  testWidgets('phase switch updates content; logging shows confirmation', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Autumn'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Autumn'));
    await tester.pumpAndSettle();
    expect(find.text('${CyclePhase.luteal.label} phase · Estimated'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Period'), -200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Period'));
    await tester.pump();
    expect(find.text('Period logged'), findsOneWidget);
  });

  testWidgets('preview meets tap-target and label guidelines; no overflow at 2x text', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();

    await tester.binding.setSurfaceSize(const Size(360, 740));
    await tester.pumpWidget(app(scale: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
