import 'dart:convert';
import 'dart:typed_data';

/// Minimal, standards-compliant ID3v2.3 tag prepender (UTF-16LE + cover APIC)
/// so exported `.mp3` files display title, artist, album, and artwork everywhere.
Uint8List prependId3v2TagIfNeeded(
  Uint8List mp3Bytes, {
  String? title,
  String? artist,
  String? album,
  Uint8List? coverJpegBytes,
}) {
  if (mp3Bytes.length >= 3 &&
      mp3Bytes[0] == 0x49 &&
      mp3Bytes[1] == 0x44 &&
      mp3Bytes[2] == 0x33) {
    return mp3Bytes;
  }

  final frames = BytesBuilder(copy: false);

  void addTextFrame(String id, String? value) {
    final text = value?.trim();
    if (text == null || text.isEmpty) return;
    final payload = BytesBuilder(copy: false)
      ..addByte(0x01) // UTF-16 with BOM
      ..addByte(0xFF)
      ..addByte(0xFE);
    for (final unit in text.codeUnits) {
      payload.addByte(unit & 0xFF);
      payload.addByte((unit >> 8) & 0xFF);
    }
    _appendId3v23Frame(frames, id, payload.toBytes());
  }

  addTextFrame('TIT2', title);
  addTextFrame('TPE1', artist);
  addTextFrame('TALB', album);

  if (coverJpegBytes != null && coverJpegBytes.isNotEmpty) {
    final isPng = coverJpegBytes.length >= 4 &&
        coverJpegBytes[0] == 0x89 &&
        coverJpegBytes[1] == 0x50;
    final mime = ascii.encode(isPng ? 'image/png' : 'image/jpeg');
    final apic = BytesBuilder(copy: false)
      ..addByte(0x00) // ISO-8859-1 MIME/desc
      ..add(mime)
      ..addByte(0x00)
      ..addByte(0x03) // Front cover
      ..addByte(0x00) // Empty description
      ..add(coverJpegBytes);
    _appendId3v23Frame(frames, 'APIC', apic.toBytes());
  }

  final frameBytes = frames.toBytes();
  if (frameBytes.isEmpty) return mp3Bytes;

  final size = frameBytes.length;
  final header = Uint8List.fromList([
    0x49, 0x44, 0x33, // "ID3"
    0x03, 0x00, // v2.3.0
    0x00, // Flags
    (size >> 21) & 0x7F,
    (size >> 14) & 0x7F,
    (size >> 7) & 0x7F,
    size & 0x7F,
  ]);

  return (BytesBuilder(copy: false)
        ..add(header)
        ..add(frameBytes)
        ..add(mp3Bytes))
      .toBytes();
}

void _appendId3v23Frame(BytesBuilder out, String frameId, Uint8List payload) {
  final size = payload.length;
  out.add(ascii.encode(frameId));
  out.add([
    (size >> 24) & 0xFF,
    (size >> 16) & 0xFF,
    (size >> 8) & 0xFF,
    size & 0xFF,
    0x00,
    0x00,
  ]);
  out.add(payload);
}

String sanitizeMp3FileName(String artist, String title, String fallbackId) {
  final raw = '$artist - $title'.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_').trim();
  final clean = raw.replaceAll(RegExp(r'\s+'), ' ');
  final base = clean.isEmpty || clean == '-' ? fallbackId : clean;
  final clipped = base.length > 120 ? base.substring(0, 120).trim() : base;
  return '$clipped.mp3';
}
