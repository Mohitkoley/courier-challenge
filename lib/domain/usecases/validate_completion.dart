import '../delivery.dart';

class ValidateCompletion {
  const ValidateCompletion();

  bool call(Delivery? delivery, int cash, {required bool hasPending}) =>
      delivery != null &&
      !hasPending &&
      delivery.amount != null &&
      (delivery.mode == 'cash' || delivery.mode == 'paid') &&
      cash == (delivery.mode == 'cash' ? delivery.amount : 0) &&
      (delivery.status == 'assigned' || delivery.status == 'out');
}
