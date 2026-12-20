import '../../domain/delivery.dart';
import '../../domain/string_x.dart';

abstract final class DeliveryMapper {
  static Delivery fromJson(Map<String, dynamic> json) {
    if (json['id'] is! int) throw const FormatException('Invalid delivery ID');
    final name = json['customerName'] is String
        ? json['customerName'] as String
        : null;
    final phone = json['phone'] is String ? json['phone'] as String : null;
    final notes = json['notes'] is String ? json['notes'] as String : null;
    final address = json['address'] is Map ? json['address'] as Map : const {};
    return Delivery(
      id: json['id'] as int,
      name: name.orPlaceholder('Customer'),
      phone: phone.isUsable ? phone : null,
      status: json['status'] is String ? json['status'] as String : '',
      mode: json['paymentMode'] is String ? json['paymentMode'] as String : '',
      amount: parsePence(json['amount']),
      scheduled: json['scheduledAt'] is String
          ? json['scheduledAt'] as String
          : '',
      addressText: [
        address['line1'],
        address['area'],
        address['landmark'],
      ].whereType<String>().where((value) => value.isUsable).join(', '),
      notes: notes.isUsable ? notes! : '',
      source: Map.unmodifiable(json),
    );
  }

  static Map<String, dynamic> toJson(Delivery delivery) =>
      Map<String, dynamic>.from(delivery.source);
}
