import 'dart:convert';
import 'dart:io';

const baseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:4000',
);

class ApiResponse {
  ApiResponse(this.status, this.body, this.headers);
  final int status;
  final dynamic body;
  final HttpHeaders headers;
}

class CourierApi {
  CourierApi({this.base = baseUrl, HttpClient? client})
    : client = client ?? HttpClient();
  final String base;
  final HttpClient client;

  Future<ApiResponse> get(String path) => request('GET', path);

  Future<ApiResponse> post(
    String path, {
    Map<String, dynamic>? body,
    String? key,
  }) => request('POST', path, body: body, key: key);

  Future<ApiResponse> put(String path, {Map<String, dynamic>? body}) =>
      request('PUT', path, body: body);

  void close() => client.close(force: true);

  Future<ApiResponse> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? key,
  }) async {
    final req = await client
        .openUrl(method, Uri.parse('$base$path'))
        .timeout(const Duration(seconds: 8));
    try {
      req.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer courier-demo-token',
      );
      if (key != null) req.headers.set('Idempotency-Key', key);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(const Duration(seconds: 8));
      final content = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 8));
      return ApiResponse(
        res.statusCode,
        content.isEmpty ? null : jsonDecode(content),
        res.headers,
      );
    } catch (_) {
      req.abort();
      rethrow;
    }
  }
}
