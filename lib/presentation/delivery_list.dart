import 'package:flutter/material.dart';

import '../courier.dart';
import 'delivery_page.dart';
import '../domain/string_x.dart';
import 'widgets/bottom_padding.dart';
import 'widgets/format_money.dart';
import 'widgets/status_message.dart';

class DeliveryList extends StatelessWidget {
  const DeliveryList({super.key, required this.controller});
  final CourierController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final shown = controller.deliveries.toList()
        ..sort((a, b) => a.scheduled.compareTo(b.scheduled));
      final problems = controller.queue.where((p) => p['error'] != null).length;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Kerbwise'),
          actions: [
            IconButton(
              tooltip: 'Refresh deliveries',
              onPressed: controller.loading
                  ? null
                  : () async {
                      await controller.refresh();
                      await controller.sync();
                    },
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Scrollbar(
          child: RefreshIndicator(
            onRefresh: () async {
              await controller.refresh();
              await controller.sync();
            },
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                BottomPadding.of(context, minimum: 32),
              ),
              itemCount: shown.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Deliveries',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${MaterialLocalizations.of(context).formatDecimal(shown.length)} stops  •  ${MaterialLocalizations.of(context).formatDecimal(controller.queue.length)} waiting to sync',
                      ),
                      if (controller.networkAvailable == false)
                        const StatusMessage(noNetworkMessage),
                      if (problems > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            '$problems completion${problems == 1 ? '' : 's'} need attention. Contact the office.',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (controller.message != null)
                        StatusMessage(controller.message!),
                      if ((controller.loading || !controller.initialized) &&
                          shown.isEmpty &&
                          controller.message == null)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      if (controller.initialized &&
                          !controller.loading &&
                          shown.isEmpty &&
                          controller.message == null)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 32),
                          child: Text(
                            'No deliveries to show. Pull down to refresh.',
                          ),
                        ),
                      const SizedBox(height: 16),
                    ],
                  );
                }
                final delivery = shown[index - 1];
                final pending = controller.pending(delivery.id);
                final payment = switch (delivery.mode) {
                  'cash' =>
                    'Cash ${delivery.amount == null ? 'unavailable' : delivery.amount!.formatMoney(context)}',
                  'paid' => 'Paid online',
                  _ => 'Payment unavailable',
                };
                final status = pending == null
                    ? '${delivery.status.orPlaceholder()} • $payment'
                    : pending['error'] != null
                    ? 'Needs attention'
                    : 'Completed • waiting to sync';
                return Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    title: Text(
                      delivery.name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '${delivery.addressText.orPlaceholder()}\n$status',
                    ),
                    isThreeLine: true,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => DeliveryPage(
                          controller: controller,
                          id: delivery.id,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    },
  );
}
