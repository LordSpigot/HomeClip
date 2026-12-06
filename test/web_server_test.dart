import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeclip/services/storage_service.dart';
import 'package:homeclip/services/web_server_service.dart';

/// Web server access control: PIN login, session cookie, CSRF header.
void main() {
  late WebServerService server;
  late HttpClient client;
  final addedTexts = <String>[];

  setUp(() async {
    addedTexts.clear();
    server = WebServerService(
      storage: StorageService(),
      deviceName: () => 'Test-PC',
      onUploadFile: (_, _, _) async {},
      onAddText: (text) async => addedTexts.add(text),
      onFetch: (_) async {},
    );
    await server.start();
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
  });

  Uri url(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

  Future<HttpClientResponse> post(String path, String body,
      {String? cookie, Map<String, String> headers = const {}, String type = 'application/x-www-form-urlencoded'}) async {
    final request = await client.postUrl(url(path));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.contentTypeHeader, type);
    if (cookie != null) request.headers.set(HttpHeaders.cookieHeader, cookie);
    headers.forEach(request.headers.set);
    request.write(body);
    return request.close();
  }

  Future<String> login() async {
    final response = await post('/login', 'pin=${server.pin}');
    await response.drain<void>();
    expect(response.statusCode, HttpStatus.seeOther);
    final cookie = response.cookies.firstWhere((c) => c.name == 'hc_session');
    return 'hc_session=${cookie.value}';
  }

  test('a 6-digit PIN is generated on start', () {
    expect(server.running, isTrue);
    expect(server.pin, matches(RegExp(r'^\d{6}$')));
  });

  test('without login only the PIN page is served and the API is locked', () async {
    final page = await (await client.getUrl(url('/'))).close();
    expect(page.statusCode, HttpStatus.ok);
    expect(await utf8.decodeStream(page), contains('6-stellige PIN'));

    final api = await (await client.getUrl(url('/api/items'))).close();
    await api.drain<void>();
    expect(api.statusCode, HttpStatus.unauthorized);
  });

  test('a wrong PIN is rejected', () async {
    final wrong = server.pin == '000000' ? '111111' : '000000';
    final response = await post('/login', 'pin=$wrong');
    expect(await utf8.decodeStream(response), contains('Falsche PIN'));
    expect(response.statusCode, HttpStatus.unauthorized);
  });

  test('correct PIN gives a session that can list items', () async {
    final cookie = await login();
    final request = await client.getUrl(url('/api/items'));
    request.headers.set(HttpHeaders.cookieHeader, cookie);
    final response = await request.close();
    expect(response.statusCode, HttpStatus.ok);
    final data = jsonDecode(await utf8.decodeStream(response)) as Map<String, dynamic>;
    expect(data['device'], 'Test-PC');
    expect(data['items'], isEmpty);
  });

  test('state-changing calls need the HomeClip header (CSRF)', () async {
    final cookie = await login();
    final blocked = await post('/api/text', jsonEncode({'text': 'Hallo'}),
        cookie: cookie, type: 'application/json');
    await blocked.drain<void>();
    expect(blocked.statusCode, HttpStatus.forbidden);
    expect(addedTexts, isEmpty);

    final allowed = await post('/api/text', jsonEncode({'text': 'Hallo'}),
        cookie: cookie, type: 'application/json', headers: {'X-HomeClip': '1'});
    await allowed.drain<void>();
    expect(allowed.statusCode, HttpStatus.ok);
    expect(addedTexts, ['Hallo']);
  });

  test('a new PIN logs out existing browsers', () async {
    final cookie = await login();
    server.regeneratePin();
    final request = await client.getUrl(url('/api/items'));
    request.headers.set(HttpHeaders.cookieHeader, cookie);
    final response = await request.close();
    await response.drain<void>();
    expect(response.statusCode, HttpStatus.unauthorized);
  });

  test('stop closes the port', () async {
    final port = server.port;
    await server.stop();
    expect(server.running, isFalse);
    await expectLater(
      Socket.connect(InternetAddress.loopbackIPv4, port, timeout: const Duration(seconds: 1)),
      throwsA(isA<SocketException>()),
    );
  });

  test('QR quick-login code logs in once', () async {
    final link = Uri.parse(server.quickLoginUrl('http://127.0.0.1:${server.port}'));
    Future<HttpClientResponse> open() async {
      final request = await client.getUrl(url(link.path));
      request.followRedirects = false;
      return request.close();
    }

    final first = await open();
    await first.drain<void>();
    expect(first.statusCode, HttpStatus.seeOther);
    expect(first.cookies.any((c) => c.name == 'hc_session'), isTrue);

    final again = await open();
    expect(await utf8.decodeStream(again), contains('abgelaufen'));
    expect(again.cookies.any((c) => c.name == 'hc_session'), isFalse);
  });
}
