/// Tracks an operation without discarding previously displayed data on failure.
class AsyncState<T> {
  bool loading = false;
  T? data;
  String? error;

  Future<T?> run(
    Future<T> Function() action, {
    required String errorMessage,
  }) async {
    loading = true;
    error = null;
    try {
      return data = await action();
    } catch (_) {
      error = errorMessage;
      return null;
    } finally {
      loading = false;
    }
  }
}
