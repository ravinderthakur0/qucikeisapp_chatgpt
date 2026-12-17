import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/app/quickies_app.dart';

void main() {
  testWidgets('opens the feed and moves between the three destinations', (WidgetTester tester) async {
    await tester.pumpWidget(const QuickiesApp(
      news: Text('Feed content'),
      audio: Text('Audio content'),
      profile: Text('Profile content'),
    ));
    expect(find.text('Feed content'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Audio'));
    await tester.pump();
    expect(find.text('Audio content'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Profile'));
    await tester.pump();
    expect(find.text('Profile content'), findsOneWidget);
  });
}
