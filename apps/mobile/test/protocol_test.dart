import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cellpi/protocol/crypto.dart';
import 'package:cellpi/protocol/json.dart';
import 'package:cellpi/protocol/messages.dart';
import 'package:cellpi/protocol/models.dart';
import 'package:flutter_test/flutter_test.dart';

JsonMap fixture(String name) => jsonObject(
  jsonDecode(
    File('../../packages/protocol/fixtures/$name.json').readAsStringSync(),
  ),
);

void main() {
  test('opens every TypeScript frame', () {
    final data = fixture('crypto');
    final key = base64Decode(data.read<String>('key'));
    for (final frame in data.readList('frames', jsonObject)) {
      final envelope = frame.read<JsonMap>('envelope');
      final decoded = open(key, frame.read<String>('frame'));
      expect(decoded?.seq, envelope.read<int>('seq'));
      expect(decoded?.msg, envelope.read<JsonMap>('msg'));
    }
  });

  test('derives the same hello and traffic keys as TypeScript', () {
    final data = fixture('handshake');
    final challenge = data.read<String>('challenge');
    final brokerKey = data.read<String>('brokerPublicKey');
    final key = deriveHelloKey(
      base64Decode(data.read<String>('pairingKey')),
      challenge,
      brokerKey,
    );
    final frame = data.read<String>('helloFrame');
    expect(base64Encode(key), data.read<String>('helloKey'));
    expect(open(key, frame)?.msg, containsPair('c', challenge));
    final app = Ephemeral(base64Decode(data.read<String>('appSecretKey')));
    final broker = Ephemeral(
      base64Decode(data.read<String>('brokerSecretKey')),
    );
    expect(app.publicKey, data.read<String>('appPublicKey'));
    expect(broker.publicKey, brokerKey);
    final shared = app.shared(brokerKey);
    expect(base64Encode(shared), data.read<String>('shared'));
    expect(broker.shared(app.publicKey), shared);
    final traffic = deriveTrafficKeys(key, frame, shared);
    expect(
      base64Encode(traffic.appToBroker) == data.read<String>('appToBroker'),
      isTrue,
    );
    expect(
      base64Encode(traffic.brokerToApp) == data.read<String>('brokerToApp'),
      isTrue,
    );
  });

  test('round-trips Dart frames and rejects changed or malformed input', () {
    final key = Uint8List(32);
    final msg = <String, Object?>{
      't': 'error',
      'message': 'Connection lost — π',
    };
    final frame = seal(key, 1, msg);
    final decoded = open(key, frame);
    expect(decoded?.seq, 1);
    expect(decoded?.msg, msg);
    final changed = base64Decode(frame);
    changed[changed.length - 1] ^= 1;
    expect(open(key, base64Encode(changed)), isNull);
    expect(open(Uint8List(32)..[0] = 1, frame), isNull);
    expect(open(key, '$frame!'), isNull);
  });

  test('reads pairing JSON and rejects invalid keys or ports', () {
    final json = <String, Object?>{
      'v': 2,
      'k': fixture('handshake').read<String>('pairingKey'),
      'p': 47821,
      'h': ['cellpi.local'],
      'id': 'b6f535e4-ce71-40b3-ae66-06b102aeeb28',
      'name': 'server',
    };
    final payload = PairingPayload.fromJson(json);
    expect(payload.hosts, ['cellpi.local']);
    expect(payload.hostId, json['id']);
    expect(payload.name, 'server');
    expect(payload.toJson(), json);
    for (final wrong in [
      {...json, 'v': 1},
      {...json}..remove('id'),
      {...json}..remove('name'),
      {...json, 'id': 'not-a-uuid'},
      {...json, 'name': ''},
    ]) {
      expect(() => PairingPayload.fromJson(wrong), throwsFormatException);
    }
    expect(
      () => PairingPayload.fromJson({...json, 'k': '!'}),
      throwsFormatException,
    );
    expect(
      () => PairingPayload.fromJson({...json, 'p': 80}),
      throwsFormatException,
    );
    // A second account on one computer uses another port.
    expect(PairingPayload.fromJson({...json, 'p': 47822}).toJson()['p'], 47822);
  });

  test(
    'decodes all broker types and round-trips every app message fixture',
    () {
      const brokerTypes = <String, Type>{
        'challenge': ChallengeMessage,
        'enrolled': EnrolledMessage,
        'sessions': SessionsMessage,
        'folders_result': FoldersResultMessage,
        'start_result': StartResultMessage,
        'history': HistoryMessage,
        'history_error': HistoryErrorMessage,
        'prompt_result': PromptResultMessage,
        'item': ItemMessage,
        'question': QuestionMessage,
        'question_closed': QuestionClosedMessage,
        'synced': SyncedMessage,
        'notify': NotifyMessage,
        'error': ErrorMessage,
      };
      const appTypes = {
        'hello',
        'enrol',
        'open',
        'close',
        'prompt',
        'abort',
        'new_session',
        'end_session',
        'configure',
        'answer',
        'folders',
        'start',
      };
      expect(appTypes, hasLength(12));
      expect(brokerTypes, hasLength(14));
      final seen = <String>{};
      final decoded = <BrokerMessage>[];
      for (final json in fixture('messages').readList('valid', jsonObject)) {
        final tag = json.read<String>('t');
        seen.add(tag);
        if (appTypes.contains(tag)) {
          expect(AppMessage.fromJson(json)?.toJson(), json);
        } else {
          final message = BrokerMessage.fromJson(json);
          expect(message.runtimeType, brokerTypes[tag], reason: '$json');
          if (message != null) decoded.add(message);
        }
      }
      expect(seen, {...appTypes, ...brokerTypes.keys});

      final history = decoded.whereType<HistoryMessage>().single;
      expect(history.requestId, '4');
      expect(history.commands.single.name, 'skill:review');
      expect(history.commands.single.description, 'Review changes');
      expect(history.commands.single.source, SlashCommandSource.skill);
      expect(history.models.single.ref, 'anthropic/claude');
      expect(history.models.single.name, 'Claude');
      expect(history.models.single.levels, ['off', 'high']);
      final historyError = decoded.whereType<HistoryErrorMessage>().single;
      expect(historyError.sessionId, 'session-1');
      expect(historyError.requestId, '4');

      final sessions = decoded.whereType<SessionsMessage>().toList();
      expect(sessions.map((m) => (m.visibleChat, m.canStart)), [
        (false, false),
        (true, false),
        (false, true),
      ]);
      final plain = sessions.first.sessions.single;
      expect((plain.images, plain.control, plain.thinking), (false, false, null));
      expect(plain.contextUsage, isNull);
      final capable = sessions.last.sessions.single;
      expect((capable.images, capable.control, capable.thinking), (
        true,
        true,
        'high',
      ));
      expect(capable.contextUsage, (tokens: null, window: 200000));

      expect(
        decoded.whereType<FoldersResultMessage>().map(
          (m) => '${m.requestId}:${m.folders.join(',')}',
        ),
        ['1:~/cellpi,~/code/cell', '6:'],
      );
      expect(
        decoded.whereType<StartResultMessage>().map(
          (m) => (m.requestId, m.sessionId, m.error, m.needsTrust),
        ),
        [
          ('2', 'session-2', null, false),
          ('3', null, 'Trust this folder first.', true),
        ],
      );
      expect(
        decoded.whereType<PromptResultMessage>().map(
          (m) => (m.sessionId, m.requestId, m.outcome, m.error),
        ),
        [
          ('session-1', '5', PromptOutcome.accepted, null),
          ('session-1', '7', PromptOutcome.rejected, 'Pi is busy.'),
          ('session-1', '8', PromptOutcome.unknown, null),
        ],
      );
      expect(BrokerMessage.fromJson({'t': 'unknown'}), isNull);
      expect(
        BrokerMessage.fromJson({
          't': 'sessions',
          'sessions': [false],
        }),
        isNull,
      );
    },
  );
}
