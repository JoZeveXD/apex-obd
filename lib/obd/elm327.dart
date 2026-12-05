/// ELM327 command/response client.
///
/// The ELM327 is half duplex: one command goes out, and the reply is complete
/// when the adapter prints its `>` prompt. Everything here exists to keep that
/// one-at-a-time rhythm intact, including after a reply goes missing.
library;

import 'dart:async';
import 'dart:convert';

import 'transport/transport.dart';

class ElmException implements Exception {
  ElmException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ElmTimeout extends ElmException {
  ElmTimeout(String command) : super('No reply to $command');
}

class LinkLost extends ElmException {
  LinkLost([super.message = 'Connection to the adapter was lost']);
}

/// Adapter status lines that mean "no usable data", in the adapter's words.
const _errorMarkers = [
  'NO DATA',
  'CAN ERROR',
  'UNABLE TO CONNECT',
  'BUS ERROR',
  'BUS BUSY',
  'FB ERROR',
  'DATA ERROR',
  'RX ERROR',
  'BUFFER FULL',
  'STOPPED',
  'ACT ALERT',
  'LV RESET',
  'LP ALERT',
  'ERROR',
];

class ElmReply {
  ElmReply(this.command, this.raw, this.lines, this.error);

  final String command;
  final String raw;

  /// Data lines only: echo, `SEARCHING...` and error lines removed.
  final List<String> lines;

  /// The first adapter error seen (`NO DATA`, `?`, ...), if any.
  final String? error;

  bool get isNoData => error == 'NO DATA';
  bool get ok => error == null;

  @override
  String toString() => '$command -> ${lines.join(' | ')}${error == null ? '' : ' [$error]'}';
}

ElmReply cleanReply(String command, String raw) {
  final lines = <String>[];
  String? error;
  final cmd = command.replaceAll(' ', '').toUpperCase();
  for (var line in raw.split(RegExp(r'[\r\n]+'))) {
    line = line.trim();
    if (line.isEmpty) continue;
    final upper = line.toUpperCase();
    if (upper.replaceAll(' ', '') == cmd) continue; // echo
    if (upper.startsWith('SEARCHING')) continue;
    if (upper.startsWith('BUS INIT')) {
      if (upper.contains('ERROR')) error ??= 'BUS INIT ERROR';
      continue;
    }
    if (upper == '?') {
      error ??= '?';
      continue;
    }
    if (upper.contains('<')) {
      // "<DATA ERROR" / "<RX ERROR" mark the line they follow as corrupt.
      error ??= 'DATA ERROR';
      continue;
    }
    final marker = _errorMarkers.where(upper.contains).firstOrNull;
    if (marker != null) {
      error ??= marker;
      continue;
    }
    lines.add(upper);
  }
  return ElmReply(command, raw, lines, error);
}

class Elm327 {
  Elm327(this.transport);

  final ObdTransport transport;

  /// Called once if the transport closes or errors.
  void Function(Object reason)? onLinkLost;

  /// Recent traffic, newest last. Handy when a real adapter misbehaves.
  final List<String> log = [];
  static const _logLimit = 600;

  final _rx = StringBuffer();
  Completer<String>? _pending;
  Completer<void>? _strayPrompt;
  bool _outOfSync = false;
  bool _lost = false;
  Future<void> _queue = Future.value();
  StreamSubscription<List<int>>? _sub;
  final _clock = Stopwatch()..start();

  bool get isLost => _lost;

  void attach() {
    _sub = transport.input.listen(
      _onBytes,
      onError: (Object e) => _linkDown(e),
      onDone: () => _linkDown('closed'),
      cancelOnError: true,
    );
  }

  void _note(String line) {
    final t = (_clock.elapsedMilliseconds / 1000).toStringAsFixed(3);
    log.add('$t $line');
    if (log.length > _logLimit) log.removeRange(0, log.length - _logLimit);
  }

  void _linkDown(Object reason) {
    if (_lost) return;
    _lost = true;
    _note('!! link lost: $reason');
    _pending?.completeError(LinkLost());
    _pending = null;
    onLinkLost?.call(reason);
  }

  void _onBytes(List<int> bytes) {
    for (final b in bytes) {
      if (b == 0) continue; // some clones pad with NULs
      _rx.writeCharCode(b & 0x7F);
    }
    var text = _rx.toString();
    var prompt = text.indexOf('>');
    while (prompt >= 0) {
      final reply = text.substring(0, prompt);
      text = text.substring(prompt + 1);
      final pending = _pending;
      if (pending != null) {
        _pending = null;
        pending.complete(reply);
      } else {
        // A prompt nobody was waiting for: the late end of a timed-out reply.
        _note('<< (late) ${reply.trim().replaceAll(RegExp(r'[\r\n]+'), ' | ')}');
        _outOfSync = false;
        _strayPrompt?.complete();
        _strayPrompt = null;
      }
      prompt = text.indexOf('>');
    }
    _rx
      ..clear()
      ..write(text);
  }

  /// Sends one command and waits for its prompt-terminated reply.
  Future<ElmReply> send(String command,
      {Duration timeout = const Duration(seconds: 4)}) {
    final result = _queue.then((_) => _sendNow(command, timeout));
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<ElmReply> _sendNow(String command, Duration timeout) async {
    if (_lost) throw LinkLost();
    if (_outOfSync) await _resync();

    _rx.clear();
    final pending = Completer<String>();
    _pending = pending;
    _note('> $command');
    try {
      await transport
          .write(ascii.encode('$command\r'))
          .timeout(const Duration(seconds: 2));
    } catch (e) {
      _pending = null;
      _linkDown(e);
      throw LinkLost();
    }
    final String raw;
    try {
      raw = await pending.future.timeout(timeout);
    } on TimeoutException {
      if (identical(_pending, pending)) _pending = null;
      _outOfSync = true;
      _note('!! timeout on $command (buffer: "${_rx.toString().trim()}")');
      throw ElmTimeout(command);
    }
    final reply = cleanReply(command, raw);
    _note('< ${raw.trim().replaceAll(RegExp(r'[\r\n]+'), ' | ')}');
    return reply;
  }

  /// After a timeout the adapter may still owe us a `>`. Wait for it briefly;
  /// if it never comes, ask for something harmless (`ATI`, never a bare CR,
  /// which repeats the last command) and see if the adapter answers at all.
  Future<void> _resync() async {
    final stray = Completer<void>();
    _strayPrompt = stray;
    try {
      await stray.future.timeout(const Duration(milliseconds: 1500));
      return;
    } on TimeoutException {
      _strayPrompt = null;
    }
    _note('.. resync probe');
    _rx.clear();
    final probe = Completer<String>();
    _pending = probe;
    try {
      await transport.write(ascii.encode('ATI\r'));
      await probe.future.timeout(const Duration(seconds: 2));
      _outOfSync = false;
    } catch (_) {
      _pending = null;
      _linkDown('adapter stopped answering');
      throw LinkLost('The adapter stopped answering');
    }
  }

  Future<void> close() async {
    await _sub?.cancel();
    _sub = null;
    _pending?.completeError(LinkLost('Disconnected'));
    _pending = null;
    _lost = true;
    await transport.close();
  }
}
