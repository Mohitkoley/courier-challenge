import 'package:flutter/widgets.dart';

class StatusMessage extends StatelessWidget {
  const StatusMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(message),
  );
}
