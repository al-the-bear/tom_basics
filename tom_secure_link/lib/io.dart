/// The channels of `dart:io`: a TCP socket and a WebSocket as a byte
/// channel ([TomLinkChannel]), and a WebSocket whose every message is one
/// frame ([TomHandshakeFrames]).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'tom_secure_link.dart';

/// A byte channel over a TCP [Socket].
final class TomSocketChannel implements TomLinkChannel {
  /// The channel of [socket]. Its write errors (a peer that reset the
  /// connection) end the channel instead of escaping.
  TomSocketChannel(this.socket) {
    unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
  }

  /// The socket.
  final Socket socket;

  static const Duration _drain = Duration(seconds: 5);

  @override
  Stream<List<int>> get incoming => socket;

  @override
  void send(List<int> bytes) => socket.add(bytes);

  /// Ends the channel after what was sent has gone out, so a last frame (a
  /// refusal, a final answer) reaches the other side; a peer that has gone,
  /// or does not take the rest within five seconds, ends it at once.
  @override
  Future<void> close() async {
    try {
      await socket.flush().timeout(_drain);
      await socket.close().timeout(_drain);
    } on Object {
      // Why: the peer is gone or stalled; nothing more can reach it, and the
      // socket is destroyed below either way.
    } finally {
      socket.destroy();
    }
  }
}

/// A TCP connection to [host]:[port] as a [TomSocketChannel]. Throws
/// [TomSecureLinkException] when it cannot be made within [timeout].
Future<TomSocketChannel> tomConnectSocket(
  String host,
  int port, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final Socket socket;
  try {
    socket = await Socket.connect(host, port, timeout: timeout);
  } on SocketException catch (e) {
    throw TomSecureLinkException.protocol(
      '$host:$port cannot be reached: ${e.message}',
    );
  }
  return TomSocketChannel(socket);
}

/// A byte channel over a [WebSocket]: binary messages carry the bytes
/// (a text message its UTF-8), framed as on any byte channel.
final class TomWebSocketChannel implements TomLinkChannel {
  /// The channel of [socket].
  TomWebSocketChannel(this.socket)
    : incoming = socket.map<List<int>>(
        (m) => m is String ? utf8.encode(m) : m as List<int>,
      );

  /// The WebSocket.
  final WebSocket socket;

  @override
  final Stream<List<int>> incoming;

  @override
  void send(List<int> bytes) => socket.add(bytes);

  @override
  Future<void> close() => socket.close();
}

/// A [WebSocket] whose every binary message is one whole frame, for a
/// handshake that runs over WebSocket messages (no length prefix).
final class TomWebSocketFrames implements TomHandshakeFrames {
  /// The frames of [socket]; it listens from now on.
  TomWebSocketFrames(this.socket) {
    _subscription = socket.listen(
      (m) =>
          _push(m is String ? Uint8List.fromList(utf8.encode(m)) : _bytes(m)),
      onError: (Object _) => _end(),
      onDone: _end,
    );
  }

  /// The WebSocket.
  final WebSocket socket;

  late final StreamSubscription<Object?> _subscription;
  final List<Uint8List> _pending = [];
  Completer<Uint8List?>? _waiting;
  bool _ended = false;

  static Uint8List _bytes(Object? m) =>
      m is Uint8List ? m : Uint8List.fromList(m! as List<int>);

  void _push(Uint8List frame) {
    final waiting = _waiting;
    if (waiting != null) {
      _waiting = null;
      waiting.complete(frame);
    } else {
      _pending.add(frame);
    }
  }

  void _end() {
    _ended = true;
    final waiting = _waiting;
    _waiting = null;
    waiting?.complete(null);
  }

  @override
  void send(Uint8List frame) => socket.add(frame);

  @override
  Future<Uint8List?> next(Duration timeout) {
    if (_pending.isNotEmpty) return Future.value(_pending.removeAt(0));
    if (_ended) return Future.value(null);
    final c = _waiting = Completer<Uint8List?>();
    return c.future.timeout(
      timeout,
      onTimeout: () {
        _waiting = null;
        return null;
      },
    );
  }

  /// Stops reading and closes the WebSocket.
  Future<void> close() async {
    _end();
    await _subscription.cancel();
    await socket.close();
  }
}
