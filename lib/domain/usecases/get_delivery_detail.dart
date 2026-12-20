import '../delivery.dart';
import '../repositories/delivery_reader.dart';

class GetDeliveryDetail {
  const GetDeliveryDetail(this.repository);
  final DeliveryReader repository;

  Future<Delivery> call(int id) => repository.fetchDetail(id);
}
