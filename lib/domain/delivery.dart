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
  const Delivery({
    required this.id,
    required this.name,
    required this.phone,
    required this.status,
    required this.mode,
    required this.amount,
    required this.scheduled,
    required this.addressText,
    required this.notes,
    required this.source,
  });

  final int id;
  final String name;
  final String? phone;
  final String status;
  final String mode;
  final int? amount;
  final String scheduled;
  final String addressText;
  final String notes;
  // Preserve unknown fields when updating the existing offline cache.
  final Map<String, dynamic> source;
}
