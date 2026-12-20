import 'string_x.dart';

// Currency is parsed as decimal text, never compared using floating point.
int? parsePence(Object? value) {
  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$')
      .firstMatch(value.toString().trim());
  if (match == null) return null;
  final pounds = int.tryParse(match[1]!);
  if (pounds == null || pounds > 100000000) return null;
  return pounds * 100 + int.parse((match[2] ?? '').padRight(2, '0'));
}

String money(int pence) =>
    '£${pence ~/ 100}.${(pence % 100).toString().padLeft(2, '0')}';

class Delivery {
  Delivery(this.json) {
    if (json['id'] is! int) throw const FormatException('Invalid delivery ID');
  }
  final Map<String, dynamic> json;
  int get id => json['id'] as int;
  String get name =>
      (json['customerName'] is String ? json['customerName'] as String : null)
          .orPlaceholder('Customer');
  String? get phone {
    final value = json['phone'] is String ? json['phone'] as String : null;
    return value.isUsable ? value : null;
  }

  String get status => json['status'] is String ? json['status'] as String : '';
  String get mode =>
      json['paymentMode'] is String ? json['paymentMode'] as String : '';
  int? get amount => parsePence(json['amount']);
  String get scheduled =>
      json['scheduledAt'] is String ? json['scheduledAt'] as String : '';
  Map get address => json['address'] is Map ? json['address'] as Map : const {};
  String get addressText => [
    address['line1'],
    address['area'],
    address['landmark'],
  ].whereType<String>().where((s) => s.isUsable).join(', ');
  String get notes {
    final value = json['notes'] is String ? json['notes'] as String : null;
    return value.isUsable ? value! : '';
  }
}
