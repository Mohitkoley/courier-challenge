import 'package:flutter/material.dart';

extension PenceFormatting on int {
  String formatMoney(BuildContext context) {
    final pounds = MaterialLocalizations.of(context).formatDecimal(this ~/ 100);
    return '£$pounds.${(this % 100).toString().padLeft(2, '0')}';
  }
}
