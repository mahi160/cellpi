import 'dart:convert';

import 'package:cellpi/screens/chat_screen.dart';
import 'package:cellpi/state/store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void main() {
  const images = MethodChannel('dev.cellpi/images');
  // A 1x1 PNG, so the thumbnail decodes.
  final picture = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );
  late CellPiStore store;
  late List<Map<Object?, Object?>> sent;
  List<Map<Object?, Object?>> prompts() =>
      sent.where((message) => message['t'] == 'prompt').toList();
  late List<Uint8List> clipboard;

  Future<void> open(
    WidgetTester tester, {
    bool supportsImages = true,
    String status = 'idle',
  }) async {
    clipboard = [picture];
    final bus = tester.binding.defaultBinaryMessenger;
    sent = mockTask(bus);
    bus.setMockMethodCallHandler(images, (call) async => clipboard);
    addTearDown(() {
      bus.setMockMethodCallHandler(images, null);
    });
    store = CellPiStore();
    addTearDown(store.dispose);
    hostState('connected');
    broker({
        't': 'sessions',
        'sessions': [
          {
            'id': 'session',
            'pid': 1,
            'cwd': '/test',
            'project': 'test',
            'tmux': null,
            'model': null,
            if (supportsImages) 'images': true,
            'status': status,
            'lastLine': '',
            'updatedAt': 0,
          },
        ],
    });
    await tester.pumpWidget(
      MaterialApp(home: ChatScreen(sessionId: sid('session'), store: store)),
    );
    await tester.pump();
  }

  Future<void> paste(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Attach image'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paste image'));
    await tester.pumpAndSettle();
  }

  testWidgets('a pasted screenshot is sent alone and cleared once accepted', (tester) async {
    await open(tester);
    await paste(tester);
    expect(find.bySemanticsLabel('Attached image 1'), findsOneWidget);

    await tester.tap(find.byTooltip('Send prompt'));
    await tester.pump();
    expect(prompts().single['text'], '');
    expect(prompts().single['images'], [
      {'mimeType': 'image/jpeg', 'data': base64Encode(picture)},
    ]);
    expect(find.bySemanticsLabel('Attached image 1'), findsOneWidget);

    broker({
        't': 'prompt_result',
        'sessionId': 'session',
        'requestId': prompts().single['requestId'],
        'outcome': 'accepted',
    });
    await tester.pump();
    expect(find.bySemanticsLabel('Attached image 1'), findsNothing);
  });

  testWidgets('a removed image is not sent and an empty clipboard says so', (tester) async {
    await open(tester);
    await paste(tester);
    await tester.tap(find.byTooltip('Remove image 1'));
    await tester.pump();
    expect(find.bySemanticsLabel('Attached image 1'), findsNothing);

    clipboard = [];
    await paste(tester);
    expect(find.text('No image on the clipboard.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Just words');
    await tester.pump();
    await tester.tap(find.byTooltip('Send prompt'));
    await tester.pump();
    expect(prompts().single.containsKey('images'), isFalse);
    removeHost();
  });

  testWidgets('no more than four images stay attached', (tester) async {
    await open(tester);
    clipboard = List.filled(5, picture);
    await paste(tester);
    expect(store.promptDraftFor(sid('session')).images.value, hasLength(4));
    expect(find.text('Up to 4 images per prompt.'), findsOneWidget);
  });

  testWidgets('attachments fit a narrow screen with large text and keyboard', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, status: 'working');
    clipboard = List.filled(4, picture);
    await paste(tester);
    expect(tester.takeException(), isNull);
    for (final tooltip in ['Attach image', 'Send prompt', 'Stop run']) {
      expect(tester.getRect(find.byTooltip(tooltip)).bottom, lessThanOrEqualTo(340));
    }
    expect(tester.getSize(find.byType(TextField)).width, greaterThan(90));
  });

  testWidgets('a session without image support offers no attaching', (tester) async {
    await open(tester, supportsImages: false);
    expect(find.byTooltip('Attach image'), findsNothing);
  });
}
