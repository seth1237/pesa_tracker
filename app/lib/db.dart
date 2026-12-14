import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';
import 'party_memory.dart';

/// Local storage. The phone is the main copy; the server is a synced backup.
class Store {
  final Database _db;
  Store._(this._db);

  static Future<Store> open() async {
    final db = await openDatabase(
      p.join(await getDatabasesPath(), 'pesa.db'),
      version: 4,
      onCreate: (db, _) async {
        await db.execute('''CREATE TABLE tx(
          id TEXT PRIMARY KEY, type TEXT NOT NULL, amount INTEGER NOT NULL,
          fee INTEGER NOT NULL, balance INTEGER, party TEXT NOT NULL,
          category TEXT NOT NULL, time INTEGER NOT NULL,
          updated_at INTEGER NOT NULL, dirty INTEGER NOT NULL DEFAULT 1,
          needs_review INTEGER NOT NULL DEFAULT 0)''');
        await db.execute('''CREATE TABLE budget(
          category TEXT NOT NULL, period TEXT NOT NULL, amount INTEGER NOT NULL,
          PRIMARY KEY(category, period))''');
        await db.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
        await db.execute('''CREATE TABLE custom_category(
          name TEXT PRIMARY KEY, created_at INTEGER NOT NULL)''');
        await db.execute('''CREATE TABLE party_purpose(
          party_key TEXT PRIMARY KEY,
          category TEXT NOT NULL,
          party_label TEXT NOT NULL,
          updated_at INTEGER NOT NULL)''');
      },
      onUpgrade: (db, from, to) async {
        if (from < 2) {
          await db.execute(
              'ALTER TABLE tx ADD COLUMN needs_review INTEGER NOT NULL DEFAULT 0');
          await db.execute(
              'CREATE TABLE budget_new(category TEXT NOT NULL, period TEXT NOT NULL, '
              'amount INTEGER NOT NULL, PRIMARY KEY(category, period))');
          await db.execute(
              "INSERT INTO budget_new(category, period, amount) "
              "SELECT category, 'month', amount FROM budget");
          await db.execute('DROP TABLE budget');
          await db.execute('ALTER TABLE budget_new RENAME TO budget');
        }
        if (from < 3) {
          await db.execute('''CREATE TABLE IF NOT EXISTS custom_category(
            name TEXT PRIMARY KEY, created_at INTEGER NOT NULL)''');
        }
        if (from < 4) {
          await db.execute('''CREATE TABLE IF NOT EXISTS party_purpose(
            party_key TEXT PRIMARY KEY,
            category TEXT NOT NULL,
            party_label TEXT NOT NULL,
            updated_at INTEGER NOT NULL)''');
        }
      },
    );
    final store = Store._(db);
    if (await store.get('party_purpose_seeded') != '1') {
      await store._seedPartyPurposes();
      await store.set('party_purpose_seeded', '1');
    }
    return store;
  }

  /// Learn purposes from already-classified history (newest wins).
  Future<void> _seedPartyPurposes() async {
    final rows = await _db.query(
      'tx',
      columns: ['party', 'category', 'updated_at'],
      where: 'needs_review = 0 AND category != ?',
      whereArgs: ['Other'],
      orderBy: 'updated_at ASC',
    );
    for (final r in rows) {
      final party = r['party'] as String;
      final category = r['category'] as String;
      await _db.insert(
        'party_purpose',
        {
          'party_key': partyKey(party),
          'category': category,
          'party_label': party,
          'updated_at': r['updated_at'] as int,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<String?> purposeForParty(String party) async {
    final rows = await _db.query(
      'party_purpose',
      columns: ['category'],
      where: 'party_key = ?',
      whereArgs: [partyKey(party)],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['category'] as String;
  }

  Future<void> rememberPurpose(String party, String category) async {
    if (category.trim().isEmpty || category == 'Other') return;
    await _db.insert(
      'party_purpose',
      {
        'party_key': partyKey(party),
        'category': category,
        'party_label': party.trim(),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Apply a purpose to every transaction that matches this account key.
  Future<int> applyPurposeToParty(String party, String category) async {
    final key = partyKey(party);
    final rows = await _db.query('tx', columns: ['id', 'party']);
    var n = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final r in rows) {
      final p = r['party'] as String;
      if (partyKey(p) != key) continue;
      await _db.update(
        'tx',
        {
          'category': category,
          'needs_review': 0,
          'updated_at': now,
          'dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [r['id']],
      );
      n++;
    }
    await rememberPurpose(party, category);
    return n;
  }

  /// Fix any pending rows whose account already has a remembered purpose.
  Future<int> applyRememberedToPending() async {
    final pending = await pendingReview();
    var n = 0;
    for (final t in pending) {
      final remembered = await purposeForParty(t.party);
      if (remembered == null) continue;
      await _db.update(
        'tx',
        {
          'category': remembered,
          'needs_review': 0,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
          'dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [t.id],
      );
      n++;
    }
    return n;
  }

  /// Inserts new transactions and returns only the ones that were actually added.
  /// Known accounts reuse their last purpose and skip the review prompt.
  /// Never deletes or overwrites existing rows.
  Future<List<Tx>> addNew(Iterable<Tx> items) async {
    final added = <Tx>[];
    for (final t in items) {
      final isSpend = t.type == TxType.expense || t.type == TxType.withdrawal;
      final remembered = await purposeForParty(t.party);
      final category = remembered ?? t.category;
      final review = isSpend && remembered == null;
      final saved = t.copyWith(category: category, needsReview: review);
      final row = saved.toMap()..['dirty'] = 1;
      final id =
          await _db.insert('tx', row, conflictAlgorithm: ConflictAlgorithm.ignore);
      if (id != 0) added.add(saved);
    }
    return added;
  }

  Future<List<Tx>> all() async =>
      (await _db.query('tx', orderBy: 'time DESC')).map(Tx.fromMap).toList();

  Future<List<Tx>> pendingReview() async => (await _db.query(
        'tx',
        where: 'needs_review = 1',
        orderBy: 'time DESC',
      ))
          .map(Tx.fromMap)
          .toList();

  Future<void> setCategory(
    Tx t,
    String category, {
    bool remember = true,
    bool applyToSameAccount = true,
  }) async {
    if (remember && applyToSameAccount && category != 'Other') {
      await applyPurposeToParty(t.party, category);
      return;
    }
    await _db.update(
      'tx',
      {
        ...t
            .copyWith(
              category: category,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
              needsReview: false,
            )
            .toMap(),
        'dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [t.id],
    );
    if (remember) await rememberPurpose(t.party, category);
  }

  /// Move one transaction out of its purpose without teaching the account.
  Future<void> removeFromPurpose(Tx t, {String? newCategory}) async {
    final cat = newCategory ?? 'Other';
    final needsReview = newCategory == null || newCategory == 'Other';
    await _db.update(
      'tx',
      {
        ...t
            .copyWith(
              category: cat,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
              needsReview: needsReview,
            )
            .toMap(),
        'dirty': 1,
      },
      where: 'id = ?',
      whereArgs: [t.id],
    );
  }

  /// Rename a custom purpose everywhere it is used.
  Future<void> renameCategory(String from, String to) async {
    final next = to.trim();
    if (next.isEmpty || next == from) return;
    if (next == 'Other') {
      throw Exception('Cannot rename to Other');
    }
    final exists = await _db.query(
      'custom_category',
      where: 'name = ?',
      whereArgs: [next],
      limit: 1,
    );
    if (exists.isNotEmpty) {
      throw Exception('A purpose named “$next” already exists');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((db) async {
      await db.update('tx', {'category': next, 'updated_at': now, 'dirty': 1},
          where: 'category = ?', whereArgs: [from]);
      await db.update('budget', {'category': next},
          where: 'category = ?', whereArgs: [from]);
      await db.update('party_purpose', {'category': next, 'updated_at': now},
          where: 'category = ?', whereArgs: [from]);
      final custom = await db.query('custom_category',
          where: 'name = ?', whereArgs: [from], limit: 1);
      if (custom.isNotEmpty) {
        await db.delete('custom_category', where: 'name = ?', whereArgs: [from]);
        await db.insert(
          'custom_category',
          {'name': next, 'created_at': custom.first['created_at']},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } else {
        // Built-in or ad-hoc name used on txs — keep a custom row for the new label.
        await db.insert(
          'custom_category',
          {'name': next, 'created_at': now},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  Future<List<Tx>> dirty(int limit) async =>
      (await _db.query('tx', where: 'dirty = 1', limit: limit)).map(Tx.fromMap).toList();

  Future<void> markSynced(List<Tx> sent) async {
    final batch = _db.batch();
    for (final t in sent) {
      batch.update('tx', {'dirty': 0},
          where: 'id = ? AND updated_at = ?', whereArgs: [t.id, t.updatedAt]);
    }
    await batch.commit(noResult: true);
  }

  Future<void> applyRemote(List<Tx> items) => _db.transaction((db) async {
        for (final t in items) {
          final row = {...t.toMap(), 'dirty': 0, 'needs_review': 0};
          await db.insert('tx', row, conflictAlgorithm: ConflictAlgorithm.ignore);
          await db.update('tx', row,
              where: 'id = ? AND updated_at < ?', whereArgs: [t.id, t.updatedAt]);
        }
      });

  Future<List<Budget>> budgets({BudgetPeriod? period}) async {
    final rows = period == null
        ? await _db.query('budget')
        : await _db.query('budget', where: 'period = ?', whereArgs: [period.name]);
    return [
      for (final r in rows)
        Budget(
          category: r['category'] as String,
          period: BudgetPeriod.values.byName(r['period'] as String),
          amount: r['amount'] as int,
        ),
    ];
  }

  Future<Map<String, int>> budgetMap(BudgetPeriod period) async => {
        for (final b in await budgets(period: period)) b.category: b.amount,
      };

  Future<void> setBudget(String category, BudgetPeriod period, int cents) async {
    if (cents <= 0) {
      await _db.delete('budget',
          where: 'category = ? AND period = ?', whereArgs: [category, period.name]);
    } else {
      await _db.insert(
        'budget',
        {'category': category, 'period': period.name, 'amount': cents},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<List<String>> customCategories() async {
    final rows = await _db.query('custom_category', orderBy: 'created_at ASC');
    return [for (final r in rows) r['name'] as String];
  }

  Future<void> addCustomCategory(String name) async {
    final n = name.trim();
    if (n.isEmpty) return;
    await _db.insert(
      'custom_category',
      {'name': n, 'created_at': DateTime.now().millisecondsSinceEpoch},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<bool> isCustomCategory(String name) async {
    final rows = await _db.query(
      'custom_category',
      where: 'name = ?',
      whereArgs: [name],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<String?> get(String key) async {
    final r = await _db.query('meta', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  Future<void> set(String key, String value) => _db.insert(
      'meta', {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace);
}
