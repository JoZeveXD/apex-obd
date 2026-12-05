/// Turns the text lines an ELM327 prints into per-ECU byte messages.
///
/// The client always runs with headers on (`ATH1`) and spaces off (`ATS0`),
/// so each line starts with the sender's address. How long that address is
/// depends on the bus, which is why the protocol number from `ATDPN` is needed
/// before anything can be parsed.
library;

enum Bus { can11, can29, legacy, unknown }

Bus busForProtocol(int protocol) => switch (protocol) {
      6 || 8 || 0xB || 0xC => Bus.can11,
      7 || 9 => Bus.can29,
      >= 1 && <= 5 => Bus.legacy,
      _ => Bus.unknown,
    };

/// One complete message from one ECU. [data] starts at the service byte,
/// e.g. `41 0C 1A F8` for an RPM reply.
class EcuMessage {
  const EcuMessage(this.source, this.data);

  /// Sender address as printed by the adapter: `7E8` on 11-bit CAN, `10`
  /// (the last header byte) on 29-bit CAN and legacy buses, `?` when the
  /// adapter did not print headers.
  final String source;
  final List<int> data;

  @override
  String toString() => 'EcuMessage($source, ${hexOf(data)})';
}

String hexOf(List<int> bytes) => bytes
    .map((b) => b.toRadixString(16).toUpperCase().padLeft(2, '0'))
    .join(' ');

final _hexOnly = RegExp(r'^[0-9A-F]+$');

List<int>? _bytes(String hex) {
  if (hex.length.isOdd || !_hexOnly.hasMatch(hex)) return null;
  return [
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
}

class _IsoTp {
  int? total;
  final data = <int>[];
}

/// Parses reply lines into messages. Lines that are not data (status text,
/// blanks) must already have been removed by the caller.
List<EcuMessage> parseMessages(List<String> lines, Bus bus) {
  final cleaned = [
    for (final l in lines)
      if (l.trim().isNotEmpty) l.replaceAll(' ', '').toUpperCase(),
  ];
  return switch (bus) {
    Bus.can11 => _parseCan(cleaned, 3),
    Bus.can29 => _parseCan(cleaned, 8),
    Bus.legacy => _parseLegacy(cleaned),
    Bus.unknown => _parseHeaderless(cleaned),
  };
}

List<EcuMessage> _parseCan(List<String> lines, int idLength) {
  // Some adapters ignore ATH1. Their lines are an even number of hex digits
  // (no address) or use the `0:` / `1:` multi-frame layout.
  final headered = lines.every((l) =>
      _hexOnly.hasMatch(l) && l.length > idLength && (l.length - idLength).isEven);
  if (!headered) return _parseHeaderless(lines);

  final order = <String>[];
  final frames = <String, _IsoTp>{};
  final singles = <EcuMessage>[];
  for (final line in lines) {
    final id = line.substring(0, idLength);
    final source = idLength == 8 ? id.substring(6) : id;
    final bytes = _bytes(line.substring(idLength));
    if (bytes == null || bytes.isEmpty) continue;
    final pci = bytes[0] >> 4;
    switch (pci) {
      case 0: // single frame
        final len = bytes[0] & 0x0F;
        if (len == 0 || bytes.length < 1 + len) continue;
        singles.add(EcuMessage(source, bytes.sublist(1, 1 + len)));
      case 1: // first frame
        if (bytes.length < 2) continue;
        final t = frames.putIfAbsent(source, () {
          order.add(source);
          return _IsoTp();
        });
        t.total = ((bytes[0] & 0x0F) << 8) | bytes[1];
        t.data
          ..clear()
          ..addAll(bytes.sublist(2));
      case 2: // consecutive frame
        final t = frames[source];
        if (t == null || t.total == null) continue;
        t.data.addAll(bytes.sublist(1));
      default: // flow control or garbage
        continue;
    }
  }
  final out = <EcuMessage>[...singles];
  for (final source in order) {
    final t = frames[source]!;
    if (t.total == null || t.data.length < t.total!) continue; // truncated
    out.add(EcuMessage(source, t.data.sublist(0, t.total!)));
  }
  return out;
}

List<EcuMessage> _parseLegacy(List<String> lines) {
  // 3 header bytes (priority, target, source), data, 1 checksum byte.
  final out = <EcuMessage>[];
  for (final line in lines) {
    final bytes = _bytes(line);
    if (bytes == null || bytes.length < 5) continue;
    final source =
        bytes[2].toRadixString(16).toUpperCase().padLeft(2, '0');
    out.add(EcuMessage(source, bytes.sublist(3, bytes.length - 1)));
  }
  return out;
}

/// Headers off: single-frame lines are just data; multi-frame replies are a
/// 3-digit byte count followed by `0:`, `1:` ... lines.
List<EcuMessage> _parseHeaderless(List<String> lines) {
  final out = <EcuMessage>[];
  int? total;
  final multi = <int>[];
  for (final line in lines) {
    if (RegExp(r'^[0-9A-F]{3}$').hasMatch(line)) {
      total = int.parse(line, radix: 16);
      multi.clear();
      continue;
    }
    final m = RegExp(r'^([0-9A-F]):(.*)$').firstMatch(line);
    if (m != null && total != null) {
      final b = _bytes(m.group(2)!);
      if (b != null) multi.addAll(b);
      continue;
    }
    final b = _bytes(line);
    if (b != null && b.isNotEmpty) out.add(EcuMessage('?', b));
  }
  if (total != null && multi.length >= total) {
    out.add(EcuMessage('?', multi.sublist(0, total)));
  }
  return out;
}
