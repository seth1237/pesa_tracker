/// Stable key so the same M-PESA account maps to the same purpose next time.
String partyKey(String party) {
  final raw = party.trim();
  if (raw.isEmpty) return 'name:';

  // Prefer phone / till / paybill-style numbers, including masked digits.
  final phone = RegExp(r'(?:\+?254|0)[17][\d*]{7,}').firstMatch(raw);
  if (phone != null) {
    var n = phone.group(0)!.replaceAll(RegExp(r'[^\d*]'), '');
    if (n.startsWith('254')) n = '0${n.substring(3)}';
    // Normalize masked vs full: keep digits and * in place.
    return 'tel:$n';
  }

  // Paybill / till / business numbers (often 5–7 digits near the end).
  final till = RegExp(r'\b(\d{5,8})\b').firstMatch(raw);
  if (till != null) return 'id:${till.group(1)}';

  final name = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return 'name:$name';
}
