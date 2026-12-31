import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class ApiError implements Exception {
  ApiError(this.status, this.message, [this.body]);
  final int status; // 0 = Muse could not be reached
  final String message;
  final Map<String, dynamic>? body;
  @override
  String toString() => message;
}

/// Muse's own API, signed in with the same session cookie as the web app.
class Api {
  Api(this.server, {this.session, this.timezone, http.Client? client}) : _http = client ?? http.Client();
  final String server;
  final String? timezone;
  String? session;
  final http.Client _http;

  static const _cookie = 'muse_session';

  /// "muse.example.com/" → "https://muse.example.com". Null when it is no address.
  static String? cleanServer(String raw) {
    var text = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (text.isEmpty) return null;
    if (!text.contains('://')) text = 'https://$text';
    final uri = Uri.tryParse(text);
    return uri == null || !const ['http', 'https'].contains(uri.scheme) || uri.host.isEmpty ? null : uri.origin;
  }

  Map<String, String> get _headers => {
        if (session != null) 'Cookie': '$_cookie=$session',
        'x-muse-timezone': ?timezone,
      };

  Future<dynamic> send(String method, String path, [Object? body]) async {
    final http.Response response;
    try {
      final request = http.Request(method, Uri.parse('$server/api$path'))..headers.addAll(_headers);
      if (body != null) {
        if (body is Uint8List) {
          request.headers['Content-Type'] = 'image/${body.length > 3 && body[0] == 0x89 ? 'png' : body.length > 3 && body[0] == 0x47 ? 'gif' : body.length > 3 && body[0] == 0x52 ? 'webp' : 'jpeg'}';
          request.bodyBytes = body;
        } else {
          request.headers['Content-Type'] = 'application/json';
          request.body = jsonEncode(body);
        }
      }
      response = await http.Response.fromStream(await _http.send(request).timeout(const Duration(seconds: 20))).timeout(const Duration(seconds: 30));
    } catch (_) {
      throw ApiError(0, 'Muse can’t be reached right now.');
    }
    final fresh = RegExp('$_cookie=([^;,]+)').firstMatch(response.headers['set-cookie'] ?? '')?[1];
    if (fresh != null && fresh.isNotEmpty && response.statusCode < 300) session = fresh;
    if (response.statusCode == 204) return null;
    dynamic data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      // A tunnel or proxy error page, or the wrong address.
      throw ApiError(response.statusCode < 400 ? 502 : response.statusCode, 'That address did not answer like Muse.');
    }
    if (response.statusCode >= 400) {
      final map = data is Map<String, dynamic> ? data : null;
      throw ApiError(response.statusCode, map?['error'] as String? ?? 'Muse answered ${response.statusCode}.', map);
    }
    return data;
  }

  Future<List<Map<String, dynamic>>> list(String path) async => (await send('GET', path) as List).cast<Map<String, dynamic>>();

  Future<(String, Uint8List)?> image(String path) async {
    try {
      final r = await _http.get(Uri.parse('$server$path'), headers: _headers).timeout(const Duration(seconds: 20));
      final type = r.headers['content-type'] ?? '';
      return r.statusCode == 200 && type.startsWith('image/') ? (type, r.bodyBytes) : null;
    } catch (_) {
      return null;
    }
  }
}
