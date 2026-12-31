String two(int n) => n.toString().padLeft(2, '0');

String clock(Duration d) => '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';

/// Splits a byte count into a number and a unit, such as ('11.8', 'GB').
(String, String) bytes(int n) {
  if (n < 1000 * 1000) return ((n / 1000).toStringAsFixed(0), 'KB');
  if (n < 1000 * 1000 * 1000) return ((n / 1e6).toStringAsFixed(n < 1e7 ? 1 : 0), 'MB');
  return ((n / 1e9).toStringAsFixed(1), 'GB');
}

/// 8000 becomes 8,000.
String money(int n) => n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
