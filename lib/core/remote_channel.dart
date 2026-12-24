import 'dart:async';
import 'dart:convert';

import 'package:stream_channel/stream_channel.dart';

/// Frames Drift's remote protocol as JSON text. Both ends of the WebSocket
/// must use it. Safe because the schema has no BLOB or 64-bit columns.
///
/// Not `jsonDocument`: that holds [socket]'s sink in `addStream`, so the
/// server could not close a misbehaving client.
StreamChannel<Object?> driftJsonChannel(StreamChannel<dynamic> socket) {
  final outgoing = StreamController<Object?>();
  outgoing.stream.map(jsonEncode).listen(
        socket.sink.add,
        onDone: () => unawaited(socket.sink.close()),
      );
  return StreamChannel(
    socket.stream.map((frame) => jsonDecode(frame as String)),
    outgoing.sink,
  );
}
