/// Established links over a [TomLinkChannel]: the KK link between two
/// paired devices (messages both ways, `ready` first, rekey), and the NK
/// stream from an anonymous device to a server it knows the key of
/// (plaintext both ways).
library;

import 'dart:async';
import 'dart:typed_data';

import 'channel.dart';
import 'errors.dart';
import 'noise.dart';

// The first byte of a KK link's transport plaintext.
const int _data = 0;
const int _rekey = 1;
const int _ready = 2;

/// The largest message a KK link sends in one frame, and the largest piece
/// of an NK stream.
const int tomLinkMaxPlaintext = 64 * 1024;

/// A finished KK link: messages both ways, each one encrypted frame whose
/// plaintext starts with its type (0 data, 1 rekey, 2 ready). The initiator
/// sends `ready` first, so the responder sends nothing before the initiator
/// proved its static ML-KEM key; a side rekeys its direction after
/// [rekeyFrames] frames or [rekeyAge].
final class TomKkLink {
  TomKkLink._(
    this._channel,
    this._send,
    this._receive,
    this.keys,
    this.peerPayload,
    this.peerIndex, {
    required this.underPreviousKey,
  });

  final TomLinkChannel _channel;
  final TomLinkCipher _send;
  final TomLinkCipher _receive;

  /// The handshake's keys and hash (e.g. to derive a key of the session).
  final TomLinkKeys keys;

  /// The payload the other side sent in its handshake message.
  final Uint8List peerPayload;

  /// On the responder: the index of the candidate whose key the initiator
  /// holds. 0 on the initiator.
  final int peerIndex;

  /// On the responder: whether the initiator connected under the
  /// responder's previous key ([accept]'s `previousMe`).
  final bool underPreviousKey;

  final StreamController<Uint8List> _messages = StreamController();
  TomLinkFrameReader? _frames;
  Future<void> _decrypting = Future<void>.value();
  Future<void> _sending = Future<void>.value();
  int _sentFrames = 0;
  DateTime _rekeyedAt = DateTime.now();
  bool _closed = false;

  /// After how many frames a side rekeys its direction.
  int rekeyFrames = 1 << 20;

  /// After how long a side rekeys its direction.
  Duration rekeyAge = const Duration(hours: 1);

  /// The messages the other side sends; it ends with the link.
  Stream<Uint8List> get messages => _messages.stream;

  /// Whether the link has ended.
  bool get isClosed => _closed;

  void _listen(TomLinkFrameReader frames) {
    _frames = frames;
    frames.deliver(
      (frame) => _decrypting = _decrypting.then((_) => _onFrame(frame)),
      () => unawaited(close()),
    );
  }

  Future<void> _onFrame(Uint8List frame) async {
    if (_closed) return;
    try {
      final plain = _receive.decrypt(frame);
      if (plain.isEmpty) {
        throw const TomSecureLinkException.protocol('an empty frame');
      }
      switch (plain[0]) {
        case _data:
          _messages.add(Uint8List.sublistView(plain, 1));
        case _rekey:
          _receive.rekey();
        default:
          throw const TomSecureLinkException.protocol('an unknown frame');
      }
    } on Object catch (e) {
      if (!_messages.isClosed) _messages.addError(e);
      await close();
    }
  }

  /// Sends [message] (at most [tomLinkMaxPlaintext] bytes); rekeys first
  /// when its direction is due.
  Future<void> send(List<int> message) {
    if (message.length > tomLinkMaxPlaintext) {
      throw ArgumentError.value(message.length, 'message', 'over 64 KiB');
    }
    final bytes = Uint8List.fromList(message);
    return _sending = _sending.then((_) async {
      if (_closed) return;
      if (_sentFrames >= rekeyFrames ||
          DateTime.now().difference(_rekeyedAt) >= rekeyAge) {
        _frame(_rekey, const []);
        _send.rekey();
        _sentFrames = 0;
        _rekeyedAt = DateTime.now();
      }
      _frame(_data, bytes);
    });
  }

  void _frame(int type, List<int> bytes) {
    final c = _send.encrypt([type, ...bytes]);
    _sentFrames++;
    _channel.send(tomLinkFrame(c));
  }

  /// Resolves once every message sent so far is on the channel.
  Future<void> flush() => _sending;

  /// Ends the link.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _frames?.cancel();
    await _channel.close();
    unawaited(_messages.close());
  }

  /// The initiator's side over [channel]: the KK handshake under
  /// [protocolName] with the responder recorded as [peer], sending
  /// [payload] in message 1; [check] sees the responder's payload and
  /// throws to refuse it. Then `ready`. Throws [TomSecureLinkException]
  /// when the responder does not hold [peer]'s key. [prologue], when given,
  /// is hashed into the handshake after the static keys
  /// ([TomKkInitiator.prologue]).
  static Future<TomKkLink> connect(
    TomLinkChannel channel, {
    required TomLinkKey me,
    required TomLinkPublicKey peer,
    required String protocolName,
    required List<int> payload,
    void Function(Uint8List peerPayload)? check,
    TomLinkFrameReader? reader,
    TomLinkRandom random = const TomSystemLinkRandom(),
    Duration timeout = const Duration(seconds: 15),
    List<int>? prologue,
  }) async {
    final frames = reader ?? TomLinkFrameReader(channel);
    try {
      final initiator = TomKkInitiator(
        me,
        peer,
        protocolName: protocolName,
        random: random,
        prologue: prologue,
      );
      channel.send(tomLinkFrame(await initiator.writeMessage1(payload)));
      final message2 = await frames.next(timeout);
      if (message2 == null) {
        throw const TomSecureLinkException.protocol(
          'the responder closed the link: it does not know this key, or '
          'holds another',
        );
      }
      final (peerPayload, keys) = await initiator.readMessage2(message2);
      check?.call(peerPayload);
      final link = TomKkLink._(
        channel,
        TomLinkCipher(keys.initiatorToResponder),
        TomLinkCipher(keys.responderToInitiator),
        keys,
        peerPayload,
        0,
        underPreviousKey: false,
      );
      link._frame(_ready, const []);
      link._listen(frames);
      return link;
    } on Object {
      await frames.cancel();
      await channel.close();
      rethrow;
    }
  }

  /// The responder's side over [channel]: reads message 1 from one of the
  /// [candidates] (the recorded keys of the initiators it accepts; only the
  /// one whose key it is decrypts it), lets [answer] see its index and
  /// payload and give message 2's payload (or throw to refuse), then waits
  /// for `ready`. With [previousMe], an initiator that still holds this
  /// side's previous key is answered under it ([underPreviousKey]). Throws
  /// [TomSecureLinkException] when no candidate sent message 1. [prologue]
  /// as on [connect]: both sides hash the same bytes, or nothing completes.
  static Future<TomKkLink> accept(
    TomLinkChannel channel, {
    required TomLinkKey me,
    required List<TomLinkPublicKey> candidates,
    required String protocolName,
    required FutureOr<List<int>> Function(int index, Uint8List payload) answer,
    TomLinkKey? previousMe,
    TomLinkFrameReader? reader,
    TomLinkRandom random = const TomSystemLinkRandom(),
    Duration timeout = const Duration(seconds: 15),
    List<int>? prologue,
  }) async {
    final frames = reader ?? TomLinkFrameReader(channel);
    try {
      final message1 = await frames.next(timeout);
      if (message1 == null) {
        throw const TomSecureLinkException.protocol(
          'the initiator closed the link',
        );
      }
      for (final (index, key, mine) in [
        for (var i = 0; i < candidates.length; i++) (i, candidates[i], me),
        if (previousMe != null)
          for (var i = 0; i < candidates.length; i++)
            (i, candidates[i], previousMe),
      ]) {
        final responder = TomKkResponder(
          mine,
          key,
          protocolName: protocolName,
          random: random,
          prologue: prologue,
        );
        final Uint8List payload;
        try {
          payload = await responder.readMessage1(message1);
        } on TomSecureLinkException {
          continue;
        }
        final (message2, keys) = await responder.writeMessage2(
          await answer(index, payload),
        );
        channel.send(tomLinkFrame(message2));
        final link = TomKkLink._(
          channel,
          TomLinkCipher(keys.responderToInitiator),
          TomLinkCipher(keys.initiatorToResponder),
          keys,
          payload,
          index,
          underPreviousKey: !identical(mine, me),
        );
        final readyFrame = await frames.next(timeout);
        if (readyFrame == null) {
          throw const TomSecureLinkException.protocol('no ready');
        }
        final ready = link._receive.decrypt(readyFrame);
        if (ready.length != 1 || ready[0] != _ready) {
          throw const TomSecureLinkException.protocol(
            'the first frame is not ready',
          );
        }
        link._listen(frames);
        return link;
      }
      throw const TomSecureLinkException.protocol(
        'no accepted initiator sent message 1',
      );
    } on Object {
      await frames.cancel();
      await channel.close();
      rethrow;
    }
  }
}

/// A finished NK stream: plaintext both ways, each piece of at most
/// [tomLinkMaxPlaintext] bytes one encrypted frame.
final class TomNkStream {
  TomNkStream._(
    this._channel,
    this._out,
    this._in,
    this.keys,
    this.peerPayload,
  );

  final TomLinkChannel _channel;
  final TomLinkCipher _out;
  final TomLinkCipher _in;

  /// The handshake's keys and hash.
  final TomLinkKeys keys;

  /// The payload the other side sent in its handshake message.
  final Uint8List peerPayload;

  final StreamController<Uint8List> _plaintext = StreamController();
  TomLinkFrameReader? _frames;
  Future<void> _decrypting = Future<void>.value();
  Future<void> _writing = Future<void>.value();
  bool _closed = false;

  /// The plaintext that arrives; it ends with the stream.
  Stream<Uint8List> get plaintext => _plaintext.stream;

  void _listen(TomLinkFrameReader frames) {
    _frames = frames;
    frames.deliver(
      (frame) => _decrypting = _decrypting.then((_) async {
        if (_closed) return;
        try {
          _plaintext.add(_in.decrypt(frame));
        } on Object catch (e) {
          if (!_plaintext.isClosed) _plaintext.addError(e);
          await close();
        }
      }),
      () => unawaited(close()),
    );
  }

  /// Sends [bytes], cut into pieces of at most [tomLinkMaxPlaintext], in
  /// order.
  Future<void> write(List<int> bytes) {
    final data = Uint8List.fromList(bytes);
    return _writing = _writing.then((_) {
      for (var at = 0; at < data.length; at += tomLinkMaxPlaintext) {
        if (_closed) return;
        final end = at + tomLinkMaxPlaintext < data.length
            ? at + tomLinkMaxPlaintext
            : data.length;
        _channel.send(
          tomLinkFrame(_out.encrypt(Uint8List.sublistView(data, at, end))),
        );
      }
    });
  }

  /// Ends the stream.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _frames?.cancel();
    await _channel.close();
    unawaited(_plaintext.close());
  }

  /// The initiator's side over [channel]: the NK handshake under
  /// [protocolName] to the responder whose key is [responder], sending
  /// [payload]; [check] sees the responder's payload and throws to refuse
  /// it. Throws [TomSecureLinkException].
  static Future<TomNkStream> connect(
    TomLinkChannel channel, {
    required TomLinkPublicKey responder,
    required String protocolName,
    required List<int> payload,
    void Function(Uint8List peerPayload)? check,
    TomLinkFrameReader? reader,
    TomLinkRandom random = const TomSystemLinkRandom(),
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final frames = reader ?? TomLinkFrameReader(channel);
    try {
      final initiator = TomNkInitiator(
        responder,
        protocolName: protocolName,
        random: random,
      );
      channel.send(tomLinkFrame(await initiator.writeMessage1(payload)));
      final message2 = await frames.next(timeout);
      if (message2 == null) {
        throw const TomSecureLinkException.protocol(
          'the responder did not answer',
        );
      }
      final (peerPayload, keys) = await initiator.readMessage2(message2);
      check?.call(peerPayload);
      return TomNkStream._(
        channel,
        TomLinkCipher(keys.initiatorToResponder),
        TomLinkCipher(keys.responderToInitiator),
        keys,
        peerPayload,
      ).._listen(frames);
    } on Object {
      await frames.cancel();
      await channel.close();
      rethrow;
    }
  }

  /// The responder's side over [channel] with its static key [me]: reads
  /// message 1, lets [answer] see its payload and give message 2's (or
  /// throw to refuse). Throws [TomSecureLinkException].
  static Future<TomNkStream> accept(
    TomLinkChannel channel, {
    required TomLinkKey me,
    required String protocolName,
    required FutureOr<List<int>> Function(Uint8List payload) answer,
    TomLinkFrameReader? reader,
    TomLinkRandom random = const TomSystemLinkRandom(),
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final frames = reader ?? TomLinkFrameReader(channel);
    try {
      final message1 = await frames.next(timeout);
      if (message1 == null) {
        throw const TomSecureLinkException.protocol(
          'the initiator sent nothing',
        );
      }
      final responder = TomNkResponder(
        me,
        protocolName: protocolName,
        random: random,
      );
      final payload = await responder.readMessage1(message1);
      final (message2, keys) = await responder.writeMessage2(
        await answer(payload),
      );
      channel.send(tomLinkFrame(message2));
      return TomNkStream._(
        channel,
        TomLinkCipher(keys.responderToInitiator),
        TomLinkCipher(keys.initiatorToResponder),
        keys,
        payload,
      ).._listen(frames);
    } on Object {
      await frames.cancel();
      await channel.close();
      rethrow;
    }
  }
}
