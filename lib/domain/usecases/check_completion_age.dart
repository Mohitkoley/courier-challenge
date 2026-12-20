class CheckCompletionAge {
  const CheckCompletionAge();

  bool call(DateTime? created, DateTime now) {
    if (created == null) return false;
    final age = now.difference(created);
    return !age.isNegative && age < const Duration(hours: 20);
  }
}
