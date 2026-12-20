import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../courier.dart';
import '../domain/string_x.dart';
import 'widgets/bottom_padding.dart';
import 'widgets/format_money.dart';
import 'widgets/status_message.dart';

class DeliveryPage extends StatefulWidget {
  const DeliveryPage({super.key, required this.controller, required this.id});
  final CourierController controller;
  final int id;
  @override
  State<DeliveryPage> createState() => DeliveryPageState();
}

class DeliveryPageState extends State<DeliveryPage> {
  final cash = TextEditingController();
  String? error;
  bool saving = false;
  @override
  void initState() {
    super.initState();
    widget.controller.loadDetails(widget.id);
  }

  @override
  void dispose() {
    cash.dispose();
    super.dispose();
  }

  Future<void> submit(Delivery delivery) async {
    if (saving) return;
    final entered = delivery.mode == 'paid' ? 0 : parsePence(cash.text);
    if (entered == null ||
        entered != (delivery.mode == 'paid' ? 0 : delivery.amount)) {
      setState(
        () => error = 'Enter exactly ${delivery.amount!.formatMoney(context)}.',
      );
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final ok = await widget.controller.complete(delivery, entered);
    if (!mounted) return;
    setState(() => saving = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.controller.message ?? 'Could not save delivery.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final matches = widget.controller.deliveries.where(
        (d) => d.id == widget.id,
      );
      if (matches.isEmpty) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text('Delivery no longer available.')),
        );
      }
      final d = matches.first;
      final pending = widget.controller.pending(d.id);
      final valid = d.amount != null && (d.mode == 'cash' || d.mode == 'paid');
      return Scaffold(
        appBar: AppBar(title: const Text('Delivery')),
        body: Scrollbar(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(20)
                .copyWith(bottom: BottomPadding.of(context, minimum: 20)),
            children: [
              Text(
                d.name,
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Text(
                d.addressText.orPlaceholder(),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (widget.controller.networkAvailable == false)
                const StatusMessage(noNetworkMessage),
              if (widget.controller.detailMessages[widget.id] != null)
                StatusMessage(widget.controller.detailMessages[widget.id]!),
              if (d.notes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(d.notes),
                ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: d.phone == null || d.phone!.isEmpty
                    ? null
                    : () async {
                        try {
                          await channel.invokeMethod<void>('dial', d.phone);
                        } catch (_) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Could not open the dialer.'),
                              ),
                            );
                          }
                        }
                      },
                icon: const Icon(Icons.phone),
                label: Text(
                  d.phone == null || d.phone!.isEmpty
                      ? 'Phone number unavailable'
                      : 'Call customer',
                ),
              ),
              const SizedBox(height: 24),
              Text(
                valid
                    ? 'Amount due: ${(d.mode == 'paid' ? 0 : d.amount!).formatMoney(context)}'
                    : 'Amount due unavailable',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              if (pending != null) ...[
                Text(
                  pending['error'] as String? ??
                      'Delivery saved on this phone and waiting to sync.',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (pending['error'] == null)
                  OutlinedButton(
                    onPressed: widget.controller.syncing
                        ? null
                        : () => widget.controller.sync(),
                    child: const Text('Try syncing'),
                  )
                else
                  const Text(
                    'Do not submit again. Keep this app’s data and contact the office to reconcile this delivery.',
                  ),
              ] else if (!valid)
                const Text(
                  'Payment details are unavailable. Contact the office before completing this delivery.',
                )
              else if (d.status == 'delivered')
                const Text('This delivery is already marked delivered.')
              else if (d.status != 'assigned' && d.status != 'out')
                const Text(
                  'This delivery cannot be completed. Contact the office.',
                )
              else ...[
                Text(
                  d.mode == 'cash'
                      ? 'Collect ${d.amount!.formatMoney(context)} in cash'
                      : 'Already paid online',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (d.mode == 'cash')
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextField(
                      controller: cash,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => submit(d),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        TextInputFormatter.withFunction(
                          (oldValue, newValue) =>
                              RegExp(r'^\d*\.?\d{0,2}$').hasMatch(newValue.text)
                              ? newValue
                              : oldValue,
                        ),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Cash collected (£)',
                        hintText: '0.00',
                        errorText: error,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: saving ? null : () => submit(d),
                  icon: const Icon(Icons.check),
                  label: const Text('Mark delivered'),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Customer not home? Call the office for instructions.',
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
