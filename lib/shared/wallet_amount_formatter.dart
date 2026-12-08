/// Groups digits the Indian way: 1234567 -> "12,34,567".
String groupIndianDigits(int value) {
  final digits = value.abs().toString();
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

/// Rupee amount with Indian grouping, e.g. 125450 -> "₹1,25,450".
String formatWalletAmount(int amount) {
  final prefix = amount < 0 ? '-' : '';
  return '$prefix₹${groupIndianDigits(amount)}';
}

String formatSignedWalletAmount(int amount) {
  final prefix = amount < 0 ? '-' : '+';
  return '$prefix₹${groupIndianDigits(amount)}';
}

String formatWalletCurrencyAmount(
  int amount, {
  String currency = 'INR',
}) {
  final safeCurrency = currency.trim().toUpperCase();
  if (safeCurrency.isEmpty || safeCurrency == 'INR') {
    return formatWalletAmount(amount);
  }
  final prefix = amount < 0 ? '-' : '';
  return '$prefix$safeCurrency ${groupIndianDigits(amount)}';
}

String formatSignedWalletCurrencyAmount(
  int amount, {
  String currency = 'INR',
}) {
  final safeCurrency = currency.trim().toUpperCase();
  if (safeCurrency.isEmpty || safeCurrency == 'INR') {
    return formatSignedWalletAmount(amount);
  }
  final prefix = amount < 0 ? '-' : '+';
  return '$prefix$safeCurrency ${groupIndianDigits(amount)}';
}

/// Short count, e.g. 1234 -> "1.2k", 2000000 -> "2M".
String formatCompactCount(int n) {
  if (n >= 1000000) {
    final v = n / 1000000;
    return '${v.toStringAsFixed(n % 1000000 == 0 ? 0 : 1)}M';
  }
  // 999950–999999 would round to a malformed "1000.0k"; show "1M".
  if (n >= 999950) return '1M';
  if (n >= 1000) {
    final v = n / 1000;
    return '${v.toStringAsFixed(n % 1000 == 0 ? 0 : 1)}k';
  }
  return '$n';
}
