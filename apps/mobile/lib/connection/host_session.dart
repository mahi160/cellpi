import 'dart:convert';

const _prefix = 'cellpi.session:';

typedef HostSession = ({String hostId, String sessionId});

String localSessionId(String hostId, String sessionId) =>
    '$_prefix${jsonEncode([hostId, sessionId])}';

HostSession? splitSessionId(String localId) {
  if (!localId.startsWith(_prefix)) return null;
  try {
    return switch (jsonDecode(localId.substring(_prefix.length))) {
      [final String hostId, final String sessionId]
          when hostId.isNotEmpty && sessionId.isNotEmpty =>
        (hostId: hostId, sessionId: sessionId),
      _ => null,
    };
  } on FormatException {
    return null;
  }
}
