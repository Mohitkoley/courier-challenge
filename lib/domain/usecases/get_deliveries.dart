import '../delivery.dart';
import '../repositories/delivery_reader.dart';

class GetDeliveries {
  const GetDeliveries(this.repository);
  final DeliveryReader repository;

  Future<List<Delivery>> call() => repository.fetchAll();
}
