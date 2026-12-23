import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bugsday/theme/ladybug_theme.dart';
import 'package:bugsday/theme/ladybug_card.dart';
import 'package:bugsday/theme/ladybug_button.dart';

void main() {
  testWidgets('Ladybug UI responsive layout test at 320dp width', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320 * 2, 640 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: LadybugTheme.darkTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                const LadybugCard(
                  child: Text('Card Content at 320dp'),
                ),
                LadybugButton(
                  text: 'Start Testing',
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Card Content at 320dp'), findsOneWidget);
    expect(find.text('Start Testing'), findsOneWidget);
  });

  testWidgets('Ladybug UI responsive layout test at 411dp width', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(411 * 2.6, 891 * 2.6);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: LadybugTheme.darkTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                const LadybugCard(
                  child: Text('Card Content at 411dp'),
                ),
                LadybugButton(
                  text: 'Start Testing',
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Card Content at 411dp'), findsOneWidget);
    expect(find.text('Start Testing'), findsOneWidget);
  });
}
