import 'package:cellpi/widgets/composer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const speech = MethodChannel('dev.cellpi/speech');

  testWidgets('dictation lands at the cursor and is never sent by itself', (
    tester,
  ) async {
    Future<Object?> Function() hear = () async => ' the failing tests ';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      speech,
      (_) => hear(),
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        speech,
        null,
      ),
    );
    final text = TextEditingController(text: 'Fix please')
      ..selection = const TextSelection.collapsed(offset: 3);
    addTearDown(text.dispose);
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Composer(
            controller: text,
            connected: true,
            working: false,
            waiting: false,
            commands: const [],
            send: (prompt, _) => sent.add(prompt),
            stop: () {},
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Dictate'));
    await tester.pump();
    expect(text.text, 'Fix the failing tests please');
    expect(text.selection.baseOffset, 'Fix the failing tests'.length);
    expect(sent, isEmpty);

    hear = () async => null;
    await tester.tap(find.byTooltip('Dictate'));
    await tester.pump();
    expect(text.text, 'Fix the failing tests please');

    hear = () async => throw PlatformException(code: 'speech');
    await tester.tap(find.byTooltip('Dictate'));
    await tester.pump();
    expect(find.text('No speech recognition on this phone.'), findsOneWidget);
  });
}
