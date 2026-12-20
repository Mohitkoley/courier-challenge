import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/courier_api.dart';
import '../data/delivery_repository.dart';
import '../data/device_store.dart';
import '../data/mappers/delivery_mapper.dart';
import '../domain/delivery.dart';
import '../domain/usecases/check_completion_age.dart';
import '../domain/usecases/get_deliveries.dart';
import '../domain/usecases/get_delivery_detail.dart';
import '../domain/usecases/validate_completion.dart';
import 'async_state.dart';

/// Owns the cached list and durable completion queue for one app session.
class CourierController extends ChangeNotifier {
  CourierController(this.api, this.store)
    : repository = DeliveryRepository(api);
  final CourierApi api;
  final DeliveryRepository repository;
  final DeviceStore store;
  List<Delivery> deliveries = [];
  List<Map<String, dynamic>> queue = [];
  String? message;
  final refreshState = AsyncState<List<Delivery>>();
  final Map<int, AsyncState<Delivery>> detailStates = {};
  bool get loading => refreshState.loading;
  Map<int, String> get detailMessages => {
    for (final entry in detailStates.entries)
      if (entry.value.error != null) entry.key: entry.value.error!,
  };
  bool syncing = false;
  bool initialized = false;
  bool? networkAvailable;
  Timer? timer;
  bool _disposed = false;
  bool _retryOnReconnect = false;
  final Set<int> _completing = {};
  Future<void> _commits = Future.value();

  void changed() {
    if (!_disposed) notifyListeners();
  }

  void updateNetworkAvailability(bool? available) {
    if (_disposed || networkAvailable == available) return;
    networkAvailable = available;
    changed();
    if (available == true) {
      if (syncing) {
        _retryOnReconnect = true;
      } else {
        unawaited(sync());
      }
    }
  }

  Future<void> init() async {
    try {
      final raw = await store.read();
      if (raw != null) {
        final saved = jsonDecode(raw) as Map<String, dynamic>;
        deliveries = (saved['deliveries'] as List)
            .map((e) => DeliveryMapper.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        queue = (saved['queue'] as List)
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {
      message = 'Could not read saved deliveries. Restart the app or contact the office.';
      changed();
      return;
    }
    if (_disposed) return;
    initialized = true;
    changed();
    await refresh();
    if (_disposed) return;
    await sync();
    if (!_disposed) {
      timer = Timer.periodic(const Duration(seconds: 30), (_) => sync());
    }
  }

  Future<void> save() => store.write(
    jsonEncode({
      'deliveries': deliveries.map(DeliveryMapper.toJson).toList(),
      'queue': queue,
    }),
  );

  /// Serialize mutations with their atomic writes; a failed write rolls back only that mutation.
  Future<T> _commit<T>(T Function() update) {
    final result = Completer<T>();
    _commits = _commits.then((_) async {
      final previousDeliveries = List<Delivery>.of(deliveries);
      final previousQueue = queue
          .map((item) => Map<String, dynamic>.of(item))
          .toList();
      try {
        final value = update();
        await save();
        result.complete(value);
      } catch (error, stack) {
        deliveries = previousDeliveries;
        queue = previousQueue;
        result.completeError(error, stack);
      }
    });
    return result.future;
  }

  Future<void> refresh() async {
    if (loading || !initialized) return;
    final startingStatuses = {
      for (final delivery in deliveries) delivery.id: delivery.status,
    };
    final fetch = refreshState.run(
      GetDeliveries(repository).call,
      errorMessage: 'Could not refresh. Showing saved deliveries if available.',
    );
    changed();
    try {
      final rows = await fetch;
      refreshState.loading = true;
      if (rows == null) {
        message = refreshState.error;
        return;
      }
      try {
        await _commit(() {
          final current = {
            for (final delivery in deliveries) delivery.id: delivery,
          };
          for (var i = 0; i < rows.length; i++) {
            final recent = current[rows[i].id];
            if (recent != null) {
              final incoming = DeliveryMapper.toJson(rows[i]);
              final previous = DeliveryMapper.toJson(recent);
              rows[i] = DeliveryMapper.fromJson({
                if (!incoming.containsKey('notes') &&
                    previous.containsKey('notes'))
                  'notes': previous['notes'],
                ...incoming,
                if (recent.status == 'delivered' &&
                    startingStatuses[recent.id] != 'delivered')
                  'status': 'delivered',
              });
            }
          }
          final ids = rows.map((d) => d.id).toSet();
          rows.addAll(
            deliveries.where(
              (d) => pending(d.id) != null && !ids.contains(d.id),
            ),
          );
          deliveries = rows;
        });
        message = null;
      } catch (_) {
        message =
            'Could not save refreshed deliveries. Showing saved deliveries.';
      }
    } catch (_) {
      message = 'Could not refresh. Showing saved deliveries if available.';
    } finally {
      refreshState.loading = false;
      changed();
    }
  }

  Future<void> loadDetails(int id) async {
    final state = detailStates.putIfAbsent(id, AsyncState<Delivery>.new);
    final original = deliveries.where((d) => d.id == id).firstOrNull?.status;
    final fetch = state.run(
      () => GetDeliveryDetail(repository)(id),
      errorMessage: 'Additional delivery details could not be refreshed. Showing saved information.',
    );
    try {
      final updated = await fetch;
      if (updated == null) return;
      await _commit(() {
        final index = deliveries.indexWhere((d) => d.id == id);
        if (index >= 0) {
          final current = deliveries[index];
          deliveries[index] =
              current.status == 'delivered' && original != 'delivered'
              ? DeliveryMapper.fromJson({
                  ...DeliveryMapper.toJson(updated),
                  'status': 'delivered',
                })
              : updated;
        }
      });
    } catch (_) {
      state.error = 'Additional delivery details could not be refreshed. Showing saved information.';
    } finally {
      changed();
    }
  }

  Map<String, dynamic>? pending(int id) {
    for (final item in queue) {
      if (item['id'] == id) return item;
    }
    return null;
  }

  Future<bool> complete(Delivery delivery, int cash) async {
    bool canComplete() {
      final current = deliveries.where((d) => d.id == delivery.id).firstOrNull;
      return const ValidateCompletion()(
        current,
        cash,
        hasPending: pending(delivery.id) != null,
      );
    }

    if (_completing.contains(delivery.id) || !canComplete()) {
      return false;
    }
    _completing.add(delivery.id);
    try {
      final random = Random.secure();
      final key = base64Url.encode(
        List<int>.generate(24, (_) => random.nextInt(256)),
      );
      final now = DateTime.now().toUtc().toIso8601String();
      final saved = await _commit(() {
        if (!canComplete()) return false;
        queue.add({
          'id': delivery.id,
          'cash': cash,
          'key': key,
          'created': now,
          'error': null,
        });
        return true;
      });
      if (!saved) return false;
      changed();
      unawaited(sync());
      return true;
    } catch (_) {
      message = 'Could not save completion on this phone. Please try again.';
      changed();
      return false;
    } finally {
      _completing.remove(delivery.id);
    }
  }

  Future<void> sync() async {
    if (syncing || !initialized || queue.isEmpty) return;
    syncing = true;
    changed();
    try {
      for (final snapshot in List<Map<String, dynamic>>.of(queue)) {
        final id = snapshot['id'] as int;
        final item = pending(id);
        if (item == null || item['error'] != null) continue;
        final created = DateTime.tryParse(item['created'] as String? ?? '');
        if (!const CheckCompletionAge()(created, DateTime.now().toUtc())) {
          await _commit(
            () => pending(id)?['error'] = 'Pending too long or phone clock changed. Contact the office before retrying.',
          );
          continue;
        }
        final retryAt = DateTime.tryParse(item['retryAt'] as String? ?? '');
        if (retryAt != null && DateTime.now().toUtc().isBefore(retryAt)) {
          continue;
        }
        ApiResponse res;
        try {
          res = await repository.complete(
            id,
            key: item['key'] as String,
            body: {
              'cashCollected': (item['cash'] as int) / 100,
              'deliveredAt': item['created'],
            },
          );
        } catch (_) {
          // A timeout may follow a successful server commit; keep the same key and payload.
          break;
        }
        if (res.status == 200) {
          await _commit(() {
            final index = deliveries.indexWhere((d) => d.id == id);
            if (index >= 0) {
              deliveries[index] = DeliveryMapper.fromJson({
                ...DeliveryMapper.toJson(deliveries[index]),
                'status': 'delivered',
              });
            }
            queue.removeWhere((entry) => entry['id'] == id);
          });
        } else if (res.status == 429 || res.status >= 500) {
          if (res.status == 429) {
            final seconds =
                int.tryParse(res.headers.value('retry-after') ?? '') ?? 30;
            await _commit(
              () => pending(id)?['retryAt'] = DateTime.now()
                  .toUtc()
                  .add(Duration(seconds: seconds < 0 ? 30 : seconds))
                  .toIso8601String(),
            );
          }
          break;
        } else {
          final body = res.body is Map ? res.body as Map : {};
          final error = switch (body['code']) {
            'reassigned' =>
              'Reassigned to another courier. Contact the office.',
            'already_delivered' =>
              'Already marked delivered. Contact the office to confirm.',
            'cash_mismatch' => 'Cash amount rejected. Contact the office.',
            _ => 'Could not sync (${res.status}). Contact the office.',
          };
          try {
            await _commit(() => pending(id)?['error'] = error);
          } catch (_) {
            // Keep this item stopped in memory even when the device cannot save the response.
            pending(id)?['error'] = error;
            rethrow;
          }
        }
      }
    } catch (_) {
      message = 'Could not save sync state on this phone. Contact the office.';
    } finally {
      syncing = false;
      changed();
      if (_retryOnReconnect) {
        _retryOnReconnect = false;
        if (!_disposed && networkAvailable == true) unawaited(sync());
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    timer?.cancel();
    api.close();
    super.dispose();
  }
}
