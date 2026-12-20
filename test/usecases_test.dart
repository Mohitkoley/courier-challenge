import 'package:courier_app/courier.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeDeliveryReader implements DeliveryReader {
  final delivery = DeliveryMapper.fromJson({'id': 4});
  int? requestedId;

  @override
  Future<List<Delivery>> fetchAll() async => [delivery];

  @override
  Future<Delivery> fetchDetail(int id) async {
    requestedId = id;
    return delivery;
  }
}

void main() {
  test('delivery use cases read from the supplied repository', () async {
    final reader = FakeDeliveryReader();
    expect(await GetDeliveries(reader)(), [reader.delivery]);
    expect(await GetDeliveryDetail(reader)(4), reader.delivery);
    expect(reader.requestedId, 4);
  });

  test('completion requires an eligible delivery and exact cash', () {
    const validate = ValidateCompletion();
    Delivery delivery(String mode, String status) => DeliveryMapper.fromJson({
      'id': 1,
      'amount': '12.50',
      'paymentMode': mode,
      'status': status,
    });
    final cash = delivery('cash', 'assigned');
    expect(validate(cash, 1250, hasPending: false), isTrue);
    expect(validate(cash, 1249, hasPending: false), isFalse);
    expect(validate(cash, 1250, hasPending: true), isFalse);
    expect(validate(delivery('paid', 'out'), 0, hasPending: false), isTrue);
    expect(validate(delivery('paid', 'out'), 1250, hasPending: false), isFalse);
    expect(
      validate(delivery('cash', 'delivered'), 1250, hasPending: false),
      isFalse,
    );
    expect(validate(null, 0, hasPending: false), isFalse);
  });

  test('completion age stops at 20 hours and on invalid clocks', () {
    const checkAge = CheckCompletionAge();
    final now = DateTime.utc(2026, 12, 20);
    expect(checkAge(now.subtract(const Duration(hours: 19)), now), isTrue);
    expect(checkAge(now.subtract(const Duration(hours: 20)), now), isFalse);
    expect(checkAge(now.add(const Duration(seconds: 1)), now), isFalse);
    expect(checkAge(null, now), isFalse);
  });
}
