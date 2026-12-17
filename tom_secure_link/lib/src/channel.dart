/// The byte channels the handshakes and links run over, and their framing:
/// each frame its length as 4 bytes big-endian, then the frame.
library;

import 'dart:async';
import 'dart:typed_data';

import 'errors.dart';

/// The largest frame a reader takes (1 MiB); a longer one ends the channel.
const int tomLinkMaxFrame = 1024 * 1024;

/// A byte stream both ways: a TCP connection, a WebSocket, a relay. The
/// `io.dart` library has the socket and WebSocket implementations.
abstract interface class TomLinkChannel {
  /// The bytes that arrive.
  Stream<List<int>> get incoming;

  /// Sends [bytes].
  void send(List<int> bytes);

  /// Ends the channel.
  Future<void> close();
}

/// Whole frames both ways — what a handshake reads and writes. Over a byte
/// stream, [TomFramedChannel] adds the length prefix; a message-oriented
/// transport (a WebSocket whose every message is one frame) implements it
/// directly.
abstract interface class TomHandshakeFrames {
  /// Sends [frame].
  void send(Uint8List frame);

  /// The next frame, or null when the channel ended or [timeout] passed.
  Future<Uint8List?> next(Duration timeout);
}

/// A frame on a byte channel: the length as 4 bytes big-endian, then
/// [bytes].
Uint8List tomLinkFrame(List<int> bytes) {
  final out = Uint8List(4 + bytes.length);
  ByteData.sublistView(out).setUint32(0, bytes.length);
  out.setRange(4, out.length, bytes);
  return out;
}

/// The frames of a [TomLinkChannel]: read one by one with [next] (during a
/// handshake), or handed to a callback with [deliver] (a transport that
/// follows the handshake). A frame over [tomLinkMaxFrame], or the channel's
/// end, ends it.
final class TomLinkFrameReader {
  /// The reader of [channel]'s frames; it listens from now on.
  TomLinkFrameReader(TomLinkChannel channel) {
    _subscription = channel.incoming.listen(
      _add,
      onError: (Object e) => _end(e),
      onDone: () => _end(null),
    );
  }

  late final StreamSubscription<List<int>> _subscription;
  final BytesBuilder _buffer = BytesBuilder(copy: false);
  final List<Uint8List> _pending = [];
  Completer<Uint8List?>? _waiting;
  void Function(Uint8List frame)? _deliver;
  void Function()? _onEnd;
  bool _ended = false;
  Object? _error;

  /// The error the channel ended with (e.g. a relay that failed), or null.
  Object? get error => _error;

  void _add(List<int> bytes) {
    _buffer.add(bytes);
    var data = _buffer.takeBytes();
    while (data.length >= 4) {
      final length = ByteData.sublistView(data).getUint32(0);
      if (length > tomLinkMaxFrame) {
        _end(const TomSecureLinkException.protocol('a frame is over 1 MiB'));
        return;
      }
      if (data.length < 4 + length) break;
      _push(Uint8List.fromList(data.sublist(4, 4 + length)));
      data = data.sublist(4 + length);
    }
    _buffer.add(data);
  }

  void _push(Uint8List frame) {
    final deliver = _deliver;
    if (deliver != null) {
      deliver(frame);
      return;
    }
    final waiting = _waiting;
    if (waiting != null) {
      _waiting = null;
      waiting.complete(frame);
    } else {
      _pending.add(frame);
    }
  }

  void _end(Object? error) {
    if (_ended) return;
    _ended = true;
    _error = error;
    final waiting = _waiting;
    _waiting = null;
    waiting?.complete(null);
    _onEnd?.call();
  }

  /// The next frame, or null when the channel ended or [timeout] passed.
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

  /// From now on every frame goes to [deliver] (the ones read but not yet
  /// taken first), [onEnd] once the channel ends.
  void deliver(void Function(Uint8List frame) deliver, void Function() onEnd) {
    _deliver = deliver;
    _onEnd = onEnd;
    final pending = [..._pending];
    _pending.clear();
    pending.forEach(deliver);
    if (_ended) onEnd();
  }

  /// Stops reading.
  Future<void> cancel() async {
    _end(_error);
    await _subscription.cancel();
  }
}

/// [TomHandshakeFrames] over a [TomLinkChannel]: each frame length-prefixed
/// ([tomLinkFrame]) and read through a [TomLinkFrameReader].
final class TomFramedChannel implements TomHandshakeFrames {
  /// The frames of [channel], read by [reader] (a new one by default; pass
  /// one that has read a frame already, e.g. a first frame naming what
  /// follows).
  TomFramedChannel(this.channel, [TomLinkFrameReader? reader])
    : reader = reader ?? TomLinkFrameReader(channel);

  /// The byte channel.
  final TomLinkChannel channel;

  /// Its frames.
  final TomLinkFrameReader reader;

  @override
  void send(Uint8List frame) => channel.send(tomLinkFrame(frame));

  @override
  Future<Uint8List?> next(Duration timeout) => reader.next(timeout);
}
