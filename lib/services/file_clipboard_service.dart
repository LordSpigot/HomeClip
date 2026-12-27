import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

/// Puts a received file or picture on the system clipboard (0.13.1+).
///
/// Native side on the channel "homeclip/clipboard" (added by
/// tool/patch_platforms.py):
/// * Windows: the file as CF_HDROP (Explorer: Strg+V pastes the file) and,
///   for pictures, additionally as bitmap (CF_DIB) + "PNG", so Paint, Word,
///   WhatsApp & Co. paste the picture itself.
/// * Android: a content:// URI through HomeClip's FileProvider.
/// * iOS: the file data with its type (UIPasteboard).
class FileClipboardService {
  FileClipboardService._();

  static const _channel = MethodChannel('homeclip/clipboard');

  static bool get supported => Platform.isWindows || Platform.isAndroid || Platform.isIOS;

  /// iOS keeps the whole file in memory on the pasteboard.
  static const iosLimitBytes = 100 * 1024 * 1024;

  /// Bigger pictures are copied as file only (bitmap would need > 160 MB).
  static const _maxBitmapPixels = 40 * 1000 * 1000;

  static Future<void> copyFile(
    String path, {
    String? name,
    String? mimeType,
    bool isImage = false,
  }) async {
    if (!supported) {
      throw UnsupportedError('Kopieren von Dateien ist hier nicht möglich');
    }
    final file = File(path);
    if (!await file.exists()) throw StateError('Datei ist nicht auf diesem Gerät');
    if (Platform.isIOS && await file.length() > iosLimitBytes) {
      throw StateError('Datei ist zu groß für die Zwischenablage (max. 100 MB)');
    }
    final args = <String, Object?>{
      'path': path,
      'name': name,
      'mime': mimeType,
      'image': isImage,
    };
    if (Platform.isWindows && isImage) {
      try {
        args.addAll(await _windowsBitmap(file, mimeType));
      } catch (_) {
        // Format Windows/Flutter cannot decode (e.g. HEIC): file only.
      }
    }
    await _channel.invokeMethod<Object?>('copyFile', args);
  }

  /// CF_DIB (32 bit, bottom-up) and PNG bytes for the Windows clipboard.
  static Future<Map<String, Object?>> _windowsBitmap(File file, String? mimeType) async {
    final bytes = await file.readAsBytes();
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final width = descriptor.width;
    final height = descriptor.height;
    if (width <= 0 || height <= 0 || width * height > _maxBitmapPixels) {
      descriptor.dispose();
      buffer.dispose();
      return const {};
    }
    final codec = await descriptor.instantiateCodec();
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      if (rgba == null) return const {};
      final isPng = (mimeType ?? '').toLowerCase() == 'image/png' ||
          (bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47);
      Uint8List? png;
      if (isPng) {
        png = bytes;
      } else if (width * height <= 4 * 1000 * 1000) {
        // Keeps transparency/quality for apps that prefer PNG; skipped for
        // big photos because encoding would take seconds.
        png = (await image.toByteData(format: ui.ImageByteFormat.png))?.buffer.asUint8List();
      }
      final pixels = rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes);
      final dib = await Isolate.run(() => buildDib(pixels, width, height));
      return {'dib': dib, 'png': png};
    } finally {
      image.dispose();
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  }

  /// BITMAPINFOHEADER + bottom-up BGRA rows from straight RGBA pixels.
  static Uint8List buildDib(Uint8List rgba, int width, int height) {
    const header = 40;
    final rowBytes = width * 4;
    final out = Uint8List(header + rowBytes * height);
    final info = ByteData.view(out.buffer, 0, header);
    info.setUint32(0, header, Endian.little); // biSize
    info.setInt32(4, width, Endian.little); // biWidth
    info.setInt32(8, height, Endian.little); // biHeight > 0: bottom-up
    info.setUint16(12, 1, Endian.little); // biPlanes
    info.setUint16(14, 32, Endian.little); // biBitCount
    info.setUint32(16, 0, Endian.little); // BI_RGB
    info.setUint32(20, rowBytes * height, Endian.little); // biSizeImage
    for (var y = 0; y < height; y++) {
      var src = y * rowBytes;
      var dst = header + (height - 1 - y) * rowBytes;
      for (var x = 0; x < width; x++) {
        out[dst] = rgba[src + 2];
        out[dst + 1] = rgba[src + 1];
        out[dst + 2] = rgba[src];
        out[dst + 3] = rgba[src + 3];
        src += 4;
        dst += 4;
      }
    }
    return out;
  }
}
