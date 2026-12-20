import '../delivery.dart';

abstract interface class DeliveryReader {
  Future<List<Delivery>> fetchAll();
  Future<Delivery> fetchDetail(int id);
}
