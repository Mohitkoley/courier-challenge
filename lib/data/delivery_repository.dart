import '../domain/delivery.dart';
import '../domain/repositories/delivery_reader.dart';
import 'courier_api.dart';
import 'mappers/delivery_mapper.dart';

abstract final class ApiPaths {
  static const deliveries = '/deliveries';
  static String delivery(int id) => '$deliveries/$id';
  static String complete(int id) => '${delivery(id)}/complete';
  static String page(int? after) =>
      '$deliveries?limit=25${after == null ? '' : '&after=$after'}';
}

class DeliveryRepository implements DeliveryReader {
  DeliveryRepository(this.api);
  final CourierApi api;

  @override
  Future<List<Delivery>> fetchAll() async {
    final rows = <Delivery>[];
    int? after;
    do {
      final res = await api.get(ApiPaths.page(after));
      if (res.status != 200 || res.body is! Map) {
        throw const FormatException('Invalid delivery list');
      }
      final data = res.body as Map;
      rows.addAll(
        (data['items'] as List).map(
          (e) => DeliveryMapper.fromJson(Map<String, dynamic>.from(e)),
        ),
      );
      final next = data['next'];
      if (next != null && (next is! int || (after != null && next <= after))) {
        throw const FormatException('Invalid cursor');
      }
      after = next as int?;
    } while (after != null);
    return rows;
  }

  @override
  Future<Delivery> fetchDetail(int id) async {
    final res = await api.get(ApiPaths.delivery(id));
    if (res.status != 200 || res.body is! Map) {
      throw const FormatException('Invalid details');
    }
    final delivery = DeliveryMapper.fromJson(
      Map<String, dynamic>.from(res.body),
    );
    if (delivery.id != id) throw const FormatException('Unexpected delivery');
    return delivery;
  }

  Future<ApiResponse> complete(
    int id, {
    required String key,
    required Map<String, dynamic> body,
  }) => api.post(ApiPaths.complete(id), key: key, body: body);
}
