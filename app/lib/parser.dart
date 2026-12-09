import 'models.dart';

/// Built-in purposes. "Other" is the create-new entry and always stays last.
const baseCategories = [
  'Food & Shopping',
  'Transport',
  'Bills',
  'Airtime & Data',
  'People',
  'Cash',
  'Health',
  'Education',
  'Entertainment',
  'Savings',
  'Income',
];

const otherCategory = 'Other';

/// Full picker list: built-ins + custom purposes, with Other last.
List<String> categoriesWith(Iterable<String> custom) {
  final seen = <String>{};
  final out = <String>[];
  for (final name in [...baseCategories, ...custom]) {
    final n = name.trim();
    if (n.isEmpty || n == otherCategory || !seen.add(n)) continue;
    out.add(n);
  }
  out.add(otherCategory);
  return out;
}

/// Back-compat for older call sites.
List<String> get categories => categoriesWith(const []);

const _money = r'Ksh\.?\s?([\d,]+(?:\.\d{1,2})?)';

int _cents(String s) => (double.parse(s.replaceAll(',', '')) * 100).round();

RegExp _re(String p) => RegExp(p, caseSensitive: false);

final _code = RegExp(r'^\s*([A-Z0-9]{10})\b');
final _date = _re(r'on (\d{1,2})/(\d{1,2})/(\d{2,4}) at (\d{1,2}):(\d{2})\s?([AP]M)');
final _balance = _re(r'M-PESA (?:account )?balance is\s*:?\s*' + _money);
final _fee = _re(r'Transaction cost,?\s*' + _money);

class _Rule {
  final RegExp re;
  final TxType type;
  final String? party; // fixed name, otherwise taken from group 2
  final String? category;
  _Rule(String pattern, this.type, {this.party, this.category})
      : re = _re(pattern);
}

// Order matters: the first match wins.
final _rules = [
  _Rule('Reversal of transaction.*?' + _money + r' is credited', TxType.income,
      party: 'Reversal', category: 'Other'),
  _Rule(_money + r' (?:has been )?(?:transferred|moved) (?:to|from) (?:your )?(M-Shwari|KCB M-PESA)',
      TxType.transfer, category: 'Savings'),
  _Rule('You have received ' + _money + r' from (.+?)\s+on \d', TxType.income,
      category: 'Income'),
  _Rule(r'Withdraw ' + _money + r' from (.+?)\s*New M-PESA', TxType.withdrawal,
      category: 'Cash'),
  _Rule(r'Give ' + _money + r' cash to (.+?)\s*New M-PESA', TxType.transfer,
      category: 'Cash'),
  _Rule('You bought ' + _money + r' of airtime(?: for \d+)?', TxType.expense,
      party: 'Airtime', category: 'Airtime & Data'),
  _Rule(_money + r' (?:sent|paid) to (.+?)\.?\s+on \d', TxType.expense),
];

const _keywords = {
  'Food & Shopping': ['naivas', 'quickmart', 'carrefour', 'chandarana', 'supermarket', 'hotel', 'cafe', 'restaurant', 'butchery', 'kfc', 'java'],
  'Transport': ['uber', 'bolt', 'little cab', 'petrol', 'shell', 'total', 'rubis', 'sacco', 'railways'],
  'Bills': ['kplc', 'kenya power', 'water', 'zuku', 'dstv', 'gotv', 'rent', 'safaricom home'],
  'Airtime & Data': ['safaricom data', 'data bundle', 'airtel', 'telkom'],
  'Health': ['hospital', 'pharmacy', 'chemist', 'clinic', 'nhif', 'sha '],
  'Education': ['school', 'university', 'college', 'helb'],
  'Entertainment': ['netflix', 'showmax', 'spotify', 'betika', 'sportpesa', 'cinema'],
};

String categorize(String party) {
  final p = '${party.toLowerCase()} ';
  for (final e in _keywords.entries) {
    // Match on word starts so "total" does not match inside another word.
    if (e.value.any((k) => RegExp('\\b${RegExp.escape(k)}').hasMatch(p))) {
      return e.key;
    }
  }
  // A phone number after the name means money sent to a person.
  if (RegExp(r'(?:\+?254|0)[17][\d*]{8}').hasMatch(p)) return 'People';
  return 'Other';
}

DateTime? _parseDate(String body) {
  final m = _date.firstMatch(body);
  if (m == null) return null;
  var year = int.parse(m[3]!);
  if (year < 100) year += 2000;
  var hour = int.parse(m[4]!) % 12;
  if (m[6]!.toUpperCase() == 'PM') hour += 12;
  return DateTime(year, int.parse(m[2]!), int.parse(m[1]!), hour, int.parse(m[5]!));
}

/// Returns null for anything that is not a completed M-PESA transaction.
/// [received] is used when the message carries no date of its own.
Tx? parseMpesa(String sms, {DateTime? received}) {
  final body = sms.replaceAll(RegExp(r'\s+'), ' ').trim();
  final code = _code.firstMatch(body)?[1];
  if (code == null || !_re(r'confirmed|successfully reversed').hasMatch(body)) {
    return null;
  }
  for (final rule in _rules) {
    final m = rule.re.firstMatch(body);
    if (m == null) continue;
    final time = _parseDate(body) ?? received;
    if (time == null) return null;
    final party = (rule.party ?? m[2]!).trim();
    final balance = _balance.firstMatch(body);
    final fee = _fee.firstMatch(body);
    return Tx(
      id: code,
      type: rule.type,
      amount: _cents(m[1]!),
      fee: fee == null ? 0 : _cents(fee[1]!),
      balance: balance == null ? null : _cents(balance[1]!),
      party: party,
      category: rule.category ?? categorize(party),
      time: time,
      // The transaction time, so a later manual edit always wins on sync.
      updatedAt: time.millisecondsSinceEpoch,
    );
  }
  return null;
}
