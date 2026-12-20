import 'package:courier_app/data/mappers/delivery_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('preserves the cached payload when mapping a delivery', () {
    final json = <String, dynamic>{
      'id': 1,
      'amount': '12.50',
      'address': {'line1': 'High Street'},
      'unknownField': {'value': 42},
    };
    final delivery = DeliveryMapper.fromJson(json);

    expect(delivery.amount, 1250);
    expect(DeliveryMapper.toJson(delivery), json);
    expect(DeliveryMapper.toJson(delivery).containsKey('notes'), isFalse);
  });
}
