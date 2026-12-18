import 'dart:convert';
import 'dart:typed_data';

/// Generates a lightweight valid PNG illustration of a shop front without
/// relying on platform-specific `dart:ui` image encoding or `dart:io`.
class SampleShopPhoto {
  static String? _cachedBase64;
  static Uint8List? _cachedBytes;

  static Uint8List get bytes => _cachedBytes ??= _buildStorefrontPng();

  static String get base64 => _cachedBase64 ??= base64Encode(bytes);

  static Uint8List _buildStorefrontPng() {
    const width = 96;
    const height = 64;
    // Each scanline starts with filter byte 0 followed by RGBA pixels.
    final raw = Uint8List(height * (1 + width * 4));

    for (var y = 0; y < height; y++) {
      final rowStart = y * (1 + width * 4);
      raw[rowStart] = 0; // Filter type None
      for (var x = 0; x < width; x++) {
        final offset = rowStart + 1 + x * 4;
        final rgba = _pixelColor(x, y);
        raw[offset] = rgba[0];
        raw[offset + 1] = rgba[1];
        raw[offset + 2] = rgba[2];
        raw[offset + 3] = 255;
      }
    }

    return _encodeUncompressedPng(width, height, raw);
  }

  static List<int> _pixelColor(int x, int y) {
    // Pavement
    if (y >= 54) return const <int>[148, 163, 184];
    // Storefront bounds: x in [12..83], y in [14..53]
    if (x >= 12 && x <= 83 && y >= 14 && y <= 53) {
      // Striped awning
      if (y < 24) {
        final stripe = ((x - 12) ~/ 9).isEven;
        return stripe
            ? const <int>[15, 118, 110] // Teal
            : const <int>[255, 255, 255]; // White
      }
      // Shop window
      if (x >= 20 && x <= 48 && y >= 29 && y <= 45) {
        return const <int>[186, 230, 253];
      }
      // Shop door
      if (x >= 56 && x <= 74 && y >= 29) {
        return const <int>[120, 53, 15];
      }
      // Storefront wall
      return const <int>[254, 243, 199];
    }
    // Signboard
    if (x >= 22 && x <= 73 && y >= 5 && y <= 11) {
      return const <int>[15, 76, 92];
    }
    // Sky background
    return const <int>[224, 242, 254];
  }

  static Uint8List _encodeUncompressedPng(
    int width,
    int height,
    Uint8List scanlines,
  ) {
    final out = BytesBuilder();
    // PNG signature
    out.add(const <int>[137, 80, 78, 71, 13, 10, 26, 10]);

    // IHDR
    final ihdr = ByteData(13)
      ..setUint32(0, width)
      ..setUint32(4, height)
      ..setUint8(8, 8) // bit depth
      ..setUint8(9, 6) // RGBA
      ..setUint8(10, 0)
      ..setUint8(11, 0)
      ..setUint8(12, 0);
    _writeChunk(out, 'IHDR', ihdr.buffer.asUint8List());

    // IDAT (zlib header + uncompressed DEFLATE stored block(s) + Adler32)
    final zlibStream = BytesBuilder();
    zlibStream.add(const <int>[0x78, 0x01]); // CMF/FLG no compression

    var offset = 0;
    while (offset < scanlines.length) {
      final remaining = scanlines.length - offset;
      final blockLen = remaining > 65535 ? 65535 : remaining;
      final isFinal = offset + blockLen >= scanlines.length ? 1 : 0;
      zlibStream.addByte(isFinal);
      zlibStream.addByte(blockLen & 0xff);
      zlibStream.addByte((blockLen >> 8) & 0xff);
      final nlen = (~blockLen) & 0xffff;
      zlibStream.addByte(nlen & 0xff);
      zlibStream.addByte((nlen >> 8) & 0xff);
      zlibStream.add(scanlines.sublist(offset, offset + blockLen));
      offset += blockLen;
    }

    final adler = _adler32(scanlines);
    final adlerBytes = ByteData(4)..setUint32(0, adler);
    zlibStream.add(adlerBytes.buffer.asUint8List());
    _writeChunk(out, 'IDAT', zlibStream.toBytes());

    // IEND
    _writeChunk(out, 'IEND', Uint8List(0));
    return out.toBytes();
  }

  static void _writeChunk(BytesBuilder out, String type, Uint8List data) {
    final lenBytes = ByteData(4)..setUint32(0, data.length);
    out.add(lenBytes.buffer.asUint8List());
    final typeBytes = ascii.encode(type);
    out.add(typeBytes);
    out.add(data);

    final crcInput = Uint8List(typeBytes.length + data.length)
      ..setRange(0, typeBytes.length, typeBytes)
      ..setRange(typeBytes.length, typeBytes.length + data.length, data);
    final crcBytes = ByteData(4)..setUint32(0, _crc32(crcInput));
    out.add(crcBytes.buffer.asUint8List());
  }

  static int _adler32(Uint8List data) {
    const mod = 65521;
    var a = 1;
    var b = 0;
    for (final byte in data) {
      a = (a + byte) % mod;
      b = (b + a) % mod;
    }
    return (b << 16) | a;
  }

  static int _crc32(Uint8List data) {
    var crc = 0xffffffff;
    for (final byte in data) {
      crc ^= byte;
      for (var i = 0; i < 8; i++) {
        crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xedb88320 : (crc >>> 1);
      }
    }
    return crc ^ 0xffffffff;
  }
}
