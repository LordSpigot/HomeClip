import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

import '../models/clip_item.dart';
import 'storage_service.dart';
import 'web_ui.dart';

/// Adds an uploaded file (already written to [tempPath]) to HomeClip.
typedef WebFileUpload = Future<void> Function(
  String tempPath,
  String fileName,
  String? mimeType,
);

/// Small HTTP server for browsers in the home network.
///
/// * Only started on explicit request, never persisted: after the app is
///   closed it is off until switched on again.
/// * Access needs a random 6-digit PIN (new on every start). After login the
///   browser gets an HttpOnly, SameSite=Lax session cookie (POSTs also need
///   the X-HomeClip header). The QR code carries a one-time login code.
/// * Requests from outside private/loopback address ranges are refused.
/// * Plain HTTP: inside the home network the PIN protects access, but the
///   traffic itself is not encrypted (unlike HomeClip's device sync).
class WebServerService {
  WebServerService({
    required this.storage,
    required this.deviceName,
    required this.onUploadFile,
    required this.onAddText,
    required this.onFetch,
  });

  static const preferredPort = 8642;
  static const _cookie = 'hc_session';
  static const _sessionLifetime = Duration(hours: 12);
  static const _maxFailures = 5;
  static const _lockout = Duration(minutes: 1);

  final StorageService storage;
  final String Function() deviceName;
  final WebFileUpload onUploadFile;
  final Future<void> Function(String text) onAddText;
  final Future<void> Function(ClipItem item) onFetch;

  final _random = Random.secure();
  final Map<String, DateTime> _sessions = {};

  // One-time login codes for the QR code ("scannen = angemeldet").
  final Map<String, DateTime> _quickLogins = {};
  static const _quickLoginLifetime = Duration(minutes: 10);
  final Map<String, _Failures> _failures = {};

  HttpServer? _server;
  String _pin = '';
  int _version = 0;

  bool get running => _server != null;
  int get port => _server?.port ?? 0;
  String get pin => _pin;

  /// Bumped on every content change, so open browser tabs can refresh.
  void contentChanged() => _version++;

  Future<void> start() async {
    if (_server != null) return;
    _pin = _newPin();
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.anyIPv4, preferredPort);
    } on SocketException {
      // Port in use (e.g. by another program): take any free port.
      server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    server
      ..autoCompress = false
      ..idleTimeout = const Duration(seconds: 30)
      ..serverHeader = 'HomeClip';
    server.listen(
      (request) => unawaited(_handle(request)),
      onError: (Object _) {},
    );
    _server = server;
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _sessions.clear();
    _failures.clear();
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {}
    }
  }

  /// New PIN; logs out every browser.
  void regeneratePin() {
    _pin = _newPin();
    _sessions.clear();
    _quickLogins.clear();
  }

  /// Address for a QR code that logs the scanning phone in directly. The
  /// code works once and for 10 minutes; the PIN itself is never put into
  /// a URL (it would stay in the browser history).
  String quickLoginUrl(String baseUrl) {
    final now = DateTime.now();
    _quickLogins.removeWhere((_, expires) => now.isAfter(expires));
    final token = _newToken();
    _quickLogins[token] = now.add(_quickLoginLifetime);
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    return '$base/q/$token';
  }

  String _newPin() =>
      List.generate(6, (_) => _random.nextInt(10)).join();

  String _newToken() {
    final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  // ----------------------------------------------------------- dispatch --

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      _securityHeaders(response);
      final remote = request.connectionInfo?.remoteAddress;
      if (remote == null || !_isLocal(remote)) {
        return await _send(response, HttpStatus.forbidden, 'Nur im Heimnetz erreichbar.');
      }
      final path = request.uri.path;
      final method = request.method;

      if (path == '/favicon.svg' && method == 'GET') {
        return await _send(response, HttpStatus.ok, faviconSvg,
            type: ContentType('image', 'svg+xml', charset: 'utf-8'), cache: true);
      }
      if (path == '/style.css' && method == 'GET') {
        return await _send(response, HttpStatus.ok, webStyle,
            type: ContentType('text', 'css', charset: 'utf-8'), cache: true);
      }
      if (path == '/login' && method == 'POST') {
        return await _login(request, remote.address);
      }
      if (path.startsWith('/q/') && method == 'GET') {
        final token = path.substring(3);
        final expires = _quickLogins.remove(token);
        if (expires != null && DateTime.now().isBefore(expires)) {
          _startSession(response);
          return await _redirect(response, '/');
        }
        return await _send(response, HttpStatus.ok,
            loginPage(deviceName(), error: 'QR-Code abgelaufen – bitte PIN eingeben.'),
            type: ContentType.html);
      }

      final authed = _isAuthed(request);
      if (!authed) {
        if (path.startsWith('/api/') || path.startsWith('/files/')) {
          return await _json(response, HttpStatus.unauthorized, {'error': 'login'});
        }
        return await _send(response, HttpStatus.ok, loginPage(deviceName(), error: null),
            type: ContentType.html);
      }

      if (path == '/' && method == 'GET') {
        return await _send(response, HttpStatus.ok, appPage(deviceName()),
            type: ContentType.html);
      }
      if (path == '/app.js' && method == 'GET') {
        return await _send(response, HttpStatus.ok, webScript,
            type: ContentType('application', 'javascript', charset: 'utf-8'));
      }
      if (path == '/logout' && method == 'POST') {
        _sessions.remove(_sessionOf(request));
        response.headers.add(HttpHeaders.setCookieHeader,
            '$_cookie=; Path=/; Max-Age=0; HttpOnly; SameSite=Strict');
        return await _redirect(response, '/');
      }
      if (path == '/api/items' && method == 'GET') {
        return await _items(request);
      }
      if (path.startsWith('/files/') && (method == 'GET' || method == 'HEAD')) {
        return await _file(request, path.substring('/files/'.length));
      }

      // State-changing API calls: only from HomeClip's own page (custom
      // header + SameSite cookie = no cross-site request forgery).
      if (method == 'POST' && path.startsWith('/api/')) {
        if (request.headers.value('x-homeclip') != '1') {
          return await _json(response, HttpStatus.forbidden, {'error': 'csrf'});
        }
        if (path == '/api/upload') return await _upload(request);
        if (path == '/api/text') return await _text(request);
        if (path.startsWith('/api/fetch/')) {
          return await _fetch(request, path.substring('/api/fetch/'.length));
        }
      }
      await _send(response, HttpStatus.notFound, 'Nicht gefunden.');
    } catch (e) {
      try {
        response.statusCode = HttpStatus.internalServerError;
        response.write('Fehler: $e');
        await response.close();
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------- auth --

  Future<void> _login(HttpRequest request, String ip) async {
    final response = request.response;
    final failures = _failures[ip];
    if (failures != null && failures.lockedUntil != null &&
        DateTime.now().isBefore(failures.lockedUntil!)) {
      return _send(response, HttpStatus.tooManyRequests,
          loginPage(deviceName(), error: 'Zu viele Versuche. Bitte 1 Minute warten.'),
          type: ContentType.html);
    }
    final body = await utf8.decoder.bind(request).join().timeout(
          const Duration(seconds: 10),
        );
    final pin = Uri.splitQueryString(body)['pin']?.trim() ?? '';
    if (pin.length == 6 && pin == _pin) {
      _failures.remove(ip);
      _startSession(response);
      return _redirect(response, '/');
    }
    final next = (failures?.count ?? 0) + 1;
    _failures[ip] = _Failures(
      next >= _maxFailures ? 0 : next,
      next >= _maxFailures ? DateTime.now().add(_lockout) : null,
    );
    await Future<void>.delayed(const Duration(milliseconds: 600));
    return _send(response, HttpStatus.unauthorized,
        loginPage(deviceName(), error: 'Falsche PIN.'),
        type: ContentType.html);
  }

  void _startSession(HttpResponse response) {
    final token = _newToken();
    _sessions[token] = DateTime.now().add(_sessionLifetime);
    response.headers.add(
      HttpHeaders.setCookieHeader,
      // Lax (not Strict): the QR link is opened from the camera app, a
      // "cross-site" navigation; Strict would drop the cookie right away.
      '$_cookie=$token; Path=/; Max-Age=${_sessionLifetime.inSeconds}; HttpOnly; SameSite=Lax',
    );
  }

  String? _sessionOf(HttpRequest request) {
    try {
      for (final cookie in request.cookies) {
        if (cookie.name == _cookie) return cookie.value;
      }
    } on HttpException {
      // Malformed cookies of other software on the same host: ignore them.
    }
    return null;
  }

  bool _isAuthed(HttpRequest request) {
    final token = _sessionOf(request);
    if (token == null) return false;
    final expires = _sessions[token];
    if (expires == null) return false;
    if (DateTime.now().isAfter(expires)) {
      _sessions.remove(token);
      return false;
    }
    return true;
  }

  static bool _isLocal(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal) return true;
    final raw = address.rawAddress;
    if (address.type == InternetAddressType.IPv4) {
      return raw[0] == 10 ||
          (raw[0] == 192 && raw[1] == 168) ||
          (raw[0] == 172 && raw[1] >= 16 && raw[1] <= 31);
    }
    // IPv6 unique local addresses (fc00::/7).
    return (raw[0] & 0xFE) == 0xFC;
  }

  // ----------------------------------------------------------------- api --

  Future<void> _items(HttpRequest request) {
    final items = storage.visibleItems.map((item) {
      return {
        'id': item.id,
        'kind': item.kind.name,
        if (item.isText) 'text': item.text,
        if (item.fileName != null) 'name': item.fileName,
        if (item.mimeType != null) 'mime': item.mimeType,
        'size': item.sizeBytes,
        'created': item.createdAt.toUtc().toIso8601String(),
        'available': item.hasLocalPayload,
      };
    }).toList();
    return _json(request.response, HttpStatus.ok, {
      'version': _version,
      'device': deviceName(),
      'items': items,
    });
  }

  Future<void> _file(HttpRequest request, String id) async {
    final response = request.response;
    final item = storage.byId(Uri.decodeComponent(id));
    final path = item == null ? null : storage.payloadPath(item);
    if (item == null || item.isDeleted || path == null || !await File(path).exists()) {
      return _send(response, HttpStatus.notFound, 'Datei ist nicht auf diesem Gerät.');
    }
    final file = File(path);
    final length = await file.length();
    final mime = item.mimeType ?? lookupMimeType(path) ?? 'application/octet-stream';
    final name = item.fileName ?? p.basename(path);
    final download = request.uri.queryParameters.containsKey('download');
    // Inline only for media that cannot run script. SVG/HTML/PDF etc. are
    // always downloaded, so an uploaded file can never act as a web page.
    final safeInline = (mime.startsWith('image/') && mime != 'image/svg+xml') ||
        mime.startsWith('video/') ||
        mime.startsWith('audio/');
    ContentType contentType;
    try {
      contentType = ContentType.parse(mime);
    } catch (_) {
      contentType = ContentType.binary;
    }
    response.headers
      ..contentType = contentType
      ..set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..set(HttpHeaders.cacheControlHeader, 'private, max-age=3600')
      ..set('Content-Disposition',
          '${download || !safeInline ? 'attachment' : 'inline'}; ${_dispositionName(name)}');
    response.bufferOutput = false;

    // Single byte range: needed by Safari/iOS to play videos and for seeking.
    final range = request.headers.value(HttpHeaders.rangeHeader);
    var start = 0;
    var end = length - 1;
    if (range != null && length > 0) {
      final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range.trim());
      if (match != null) {
        final a = match.group(1)!;
        final b = match.group(2)!;
        if (a.isEmpty && b.isNotEmpty) {
          start = max(0, length - int.parse(b));
        } else if (a.isNotEmpty) {
          start = int.parse(a);
          if (b.isNotEmpty) end = min(int.parse(b), length - 1);
        }
        if (start > end || start >= length) {
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$length');
          return response.close();
        }
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$length');
      }
    }
    response.contentLength = length == 0 ? 0 : end - start + 1;
    if (request.method == 'HEAD' || length == 0) return response.close();
    await response.addStream(file.openRead(start, end + 1));
    await response.close();
  }

  Future<void> _fetch(HttpRequest request, String id) async {
    final item = storage.byId(Uri.decodeComponent(id));
    if (item == null || item.isDeleted) {
      return _json(request.response, HttpStatus.notFound, {'error': 'Eintrag nicht gefunden.'});
    }
    // Respond outside the try block, so a failing response is never
    // answered a second time from the catch clause.
    String? error;
    try {
      await onFetch(item).timeout(const Duration(minutes: 10));
    } catch (e) {
      error = _clean(e);
    }
    if (error != null) {
      return _json(request.response, HttpStatus.badGateway, {'error': error});
    }
    return _json(request.response, HttpStatus.ok, {'ok': true});
  }

  Future<void> _text(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    final data = jsonDecode(body) as Map<String, dynamic>;
    final text = (data['text'] as String? ?? '').trim();
    if (text.isEmpty) {
      return _json(request.response, HttpStatus.badRequest, {'error': 'Kein Text.'});
    }
    String? error;
    try {
      await onAddText(text);
      contentChanged();
    } catch (e) {
      error = _clean(e);
    }
    if (error != null) {
      return _json(request.response, HttpStatus.badRequest, {'error': error});
    }
    return _json(request.response, HttpStatus.ok, {'ok': true});
  }

  Future<void> _upload(HttpRequest request) async {
    final type = request.headers.contentType;
    final boundary = type?.parameters['boundary'];
    if (type?.mimeType != 'multipart/form-data' || boundary == null) {
      return _json(request.response, HttpStatus.badRequest, {'error': 'Ungültiger Upload.'});
    }
    final tempDir = await storage.webUploadDirectory();
    var added = 0;
    final errors = <String>[];
    await for (final part in MimeMultipartTransformer(boundary).bind(request)) {
      final disposition = HeaderValue.parse(part.headers['content-disposition'] ?? '');
      final rawName = disposition.parameters['filename'];
      if (rawName == null || rawName.isEmpty) {
        // Not a file field: drain it.
        await part.drain<void>();
        continue;
      }
      final fileName = _sanitizeName(_fixEncoding(rawName));
      final temp = File(p.join(
        tempDir.path,
        '${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32)}.upload',
      ));
      try {
        final sink = temp.openWrite();
        try {
          await sink.addStream(part);
        } finally {
          await sink.close();
        }
        final mime = part.headers['content-type'];
        await onUploadFile(
          temp.path,
          fileName,
          (mime == null || mime == 'application/octet-stream')
              ? lookupMimeType(fileName)
              : mime,
        );
        added++;
      } catch (e) {
        errors.add('$fileName: ${_clean(e)}');
      } finally {
        try {
          if (await temp.exists()) await temp.delete();
        } catch (_) {}
      }
    }
    if (added > 0) contentChanged();
    return _json(
      request.response,
      errors.isEmpty ? HttpStatus.ok : HttpStatus.multiStatus,
      {'added': added, if (errors.isNotEmpty) 'error': errors.join('\n')},
    );
  }

  // ------------------------------------------------------------- helpers --

  /// Browsers send UTF-8 file names in multipart headers; the parser reads
  /// header bytes as Latin-1. Re-decode, keep the original if that fails.
  static String _fixEncoding(String value) {
    try {
      return utf8.decode(latin1.encode(value));
    } catch (_) {
      return value;
    }
  }

  static String _sanitizeName(String value) {
    var name = value.replaceAll('\\', '/').split('/').last;
    name = name.replaceAll(RegExp(r'[\x00-\x1F<>:"|?*]'), '_').trim();
    if (name.isEmpty || name == '.' || name == '..') name = 'Upload';
    if (name.length > 180) {
      final ext = p.extension(name);
      name = '${name.substring(0, 180 - ext.length)}$ext';
    }
    return name;
  }

  static String _dispositionName(String name) {
    final ascii = name.replaceAll(RegExp(r'[^\x20-\x7E]|["\\]'), '_');
    return 'filename="$ascii"; filename*=UTF-8\'\'${Uri.encodeComponent(name)}';
  }

  static String _clean(Object e) =>
      '$e'.replaceFirst(RegExp(r'^(Bad state|Exception|Unsupported operation): '), '');

  static void _securityHeaders(HttpResponse response) {
    response.headers
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('X-Frame-Options', 'DENY')
      ..set('Referrer-Policy', 'no-referrer')
      ..set(
        'Content-Security-Policy',
        "default-src 'self'; img-src 'self' blob: data:; media-src 'self'; "
            "style-src 'self'; script-src 'self'; frame-ancestors 'none'; "
            "form-action 'self'; base-uri 'none'",
      );
  }

  static Future<void> _send(
    HttpResponse response,
    int status,
    String body, {
    ContentType? type,
    bool cache = false,
  }) {
    response.statusCode = status;
    response.headers.contentType = type ?? ContentType.text;
    response.headers.set(HttpHeaders.cacheControlHeader,
        cache ? 'public, max-age=86400' : 'no-store');
    response.write(body);
    return response.close();
  }

  static Future<void> _json(HttpResponse response, int status, Object body) {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
    return response.close();
  }

  static Future<void> _redirect(HttpResponse response, String location) {
    response.statusCode = HttpStatus.seeOther;
    response.headers.set(HttpHeaders.locationHeader, location);
    return response.close();
  }
}

class _Failures {
  const _Failures(this.count, this.lockedUntil);
  final int count;
  final DateTime? lockedUntil;
}
