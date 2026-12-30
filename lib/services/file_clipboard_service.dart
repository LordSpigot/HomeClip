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

  // ------------------------------------------------ reading (Windows) ----

  /// What the Windows clipboard holds besides text (0.15+): copied files
  /// (Explorer) or a picture (screenshot, "Bild kopieren" in the browser).
  /// null when there is neither, or when the copied thing is really a text
  /// that Office also offers as a picture (Excel cells, Word).
  static Future<ClipboardContent?> readWindows() async {
    if (!Platform.isWindows) return null;
    final raw = await _channel.invokeMapMethod<String, Object?>('readClipboard');
    if (raw == null) return null;
    final files = [
      for (final f in (raw['files'] as List<Object?>? ?? const []))
        if (f is String && f.isNotEmpty) f,
    ];
    if (files.isNotEmpty) return ClipboardContent.files(files);
    if (raw['office'] == true && raw['text'] == true) return null;
    final png = raw['png'];
    if (png is Uint8List && png.isNotEmpty) return ClipboardContent.image(png);
    final dib = raw['dib'];
    if (dib is Uint8List && dib.length > 40) {
      final converted = await dibToPng(dib);
      if (converted != null) return ClipboardContent.image(converted);
    }
    return null;
  }

  /// CF_DIB (BITMAPINFOHEADER + pixels) to PNG. 24/32 bit are converted by
  /// hand (32 bit "BI_RGB" usually has alpha 0 everywhere, which would make
  /// a generic BMP decoder show a transparent picture); everything else goes
  /// through the engine's BMP decoder with a file header put in front.
  static Future<Uint8List?> dibToPng(Uint8List dib) async {
    final info = ByteData.sublistView(dib);
    final headerSize = info.getUint32(0, Endian.little);
    final width = info.getInt32(4, Endian.little);
    final rawHeight = info.getInt32(8, Endian.little);
    final bits = info.getUint16(14, Endian.little);
    final compression = info.getUint32(16, Endian.little);
    final height = rawHeight.abs();
    if (width <= 0 || height <= 0 || width * height > _maxBitmapPixels) return null;
    final masks = compression == 3 && headerSize == 40 ? 12 : 0;
    final colors = info.getUint32(32, Endian.little);
    final palette = bits <= 8 ? 4 * (colors == 0 ? (1 << bits) : colors) : 0;
    final offset = headerSize + masks + palette;
    try {
      if ((bits == 32 || bits == 24) && (compression == 0 || compression == 3)) {
        final rgba = await Isolate.run(
          () => dibPixelsToRgba(dib, offset, width, rawHeight, bits),
        );
        return await _encodePng(rgba, width, height);
      }
      // Other formats: BITMAPFILEHEADER + DIB = a .bmp file.
      final bmp = Uint8List(14 + dib.length);
      final head = ByteData.sublistView(bmp);
      bmp[0] = 0x42; // 'B'
      bmp[1] = 0x4D; // 'M'
      head.setUint32(2, bmp.length, Endian.little);
      head.setUint32(10, 14 + offset, Endian.little);
      bmp.setRange(14, bmp.length, dib);
      final codec = await ui.instantiateImageCodec(bmp);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Rows of a 24/32-bit DIB (bottom-up unless the height is negative) to
  /// straight RGBA. All-zero alpha (the usual case) means opaque.
  static Uint8List dibPixelsToRgba(Uint8List dib, int offset, int width, int rawHeight, int bits) {
    final height = rawHeight.abs();
    final bytesPerPixel = bits ~/ 8;
    final stride = ((width * bits + 31) ~/ 32) * 4;
    final out = Uint8List(width * height * 4);
    var anyAlpha = false;
    for (var y = 0; y < height; y++) {
      final srcRow = rawHeight > 0 ? height - 1 - y : y;
      var src = offset + srcRow * stride;
      var dst = y * width * 4;
      for (var x = 0; x < width; x++) {
        if (src + bytesPerPixel > dib.length) break;
        out[dst] = dib[src + 2];
        out[dst + 1] = dib[src + 1];
        out[dst + 2] = dib[src];
        final a = bytesPerPixel == 4 ? dib[src + 3] : 255;
        if (a != 0) anyAlpha = true;
        out[dst + 3] = a;
        src += bytesPerPixel;
        dst += 4;
      }
    }
    if (!anyAlpha) {
      for (var i = 3; i < out.length; i += 4) {
        out[i] = 255;
      }
    }
    return out;
  }

  static Future<Uint8List?> _encodePng(Uint8List rgba, int width, int height) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    final frame = await codec.getNextFrame();
    try {
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      frame.image.dispose();
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  }

  // ------------------------------------------------------ other helpers --

  /// Opens a web link in the default browser (0.15+, native, no plugin).
  static Future<void> openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      throw StateError('Kein gültiger Link');
    }
    final ok = await _channel.invokeMethod<bool>('openUrl', {'url': uri.toString()});
    if (ok != true) throw StateError('Link konnte nicht geöffnet werden');
  }

  /// iOS: asks for up to ~30 s more running time after leaving the app, so
  /// a photo that was just added still reaches the other devices.
  static Future<void> beginBackgroundTask() async {
    if (!Platform.isIOS) return;
    try {
      await _channel.invokeMethod<Object?>('beginBackgroundTask');
    } catch (_) {}
  }

  static Future<void> endBackgroundTask() async {
    if (!Platform.isIOS) return;
    try {
      await _channel.invokeMethod<Object?>('endBackgroundTask');
    } catch (_) {}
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

/// Result of [FileClipboardService.readWindows].
class ClipboardContent {
  const ClipboardContent.files(this.files) : png = null;
  const ClipboardContent.image(Uint8List this.png) : files = const [];

  final List<String> files;
  final Uint8List? png;
}
