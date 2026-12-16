import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';
import 'party_memory.dart';

/// Local storage. The phone is the main copy; the server is a synced backup.
class Store {
  final Database _db;
  Store._(this._db);

  static Future<void> _createTogetherTables(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS goal(
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      target_cents INTEGER NOT NULL,
      due_ms INTEGER,
      source TEXT NOT NULL,
      payee TEXT,
      is_main INTEGER NOT NULL DEFAULT 0,
      closed INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS goal_contribution(
      id TEXT PRIMARY KEY,
      goal_id TEXT NOT NULL,
      amount_cents INTEGER NOT NULL,
      time_ms INTEGER NOT NULL,
      kind TEXT NOT NULL,
      tx_id TEXT,
      note TEXT)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS win_event(
      id TEXT PRIMARY KEY,
      type TEXT NOT NULL,
      day_key TEXT NOT NULL,
      meta_json TEXT,
      dismissed INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS achievement(
      id TEXT PRIMARY KEY,
      badge_key TEXT NOT NULL UNIQUE,
      unlocked_at INTEGER NOT NULL)''');
  }

  static Future<void> _createPartnerCacheTables(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS partnership_cache(
      id TEXT PRIMARY KEY,
      status TEXT NOT NULL,
      sharing_level INTEGER NOT NULL,
      invite_code TEXT NOT NULL,
      invite_link TEXT NOT NULL,
      invite_email TEXT,
      peer_name TEXT NOT NULL,
      peer_email TEXT,
      role TEXT NOT NULL,
      snapshot_json TEXT,
      expires_at TEXT,
      accepted_at TEXT,
      updated_at INTEGER NOT NULL)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS partner_reaction_cache(
      id TEXT PRIMARY KEY,
      partnership_id TEXT NOT NULL,
      kind TEXT NOT NULL,
      body_key TEXT NOT NULL,
      created_at TEXT NOT NULL,
      seen INTEGER NOT NULL DEFAULT 0)''');
  }

  static Future<void> _createRoomCacheTables(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS room_cache(
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      visibility TEXT NOT NULL,
      target_cents INTEGER NOT NULL,
      total_cents INTEGER NOT NULL,
      member_count INTEGER NOT NULL,
      invite_code TEXT NOT NULL,
      invite_link TEXT NOT NULL,
      my_role TEXT,
      status TEXT NOT NULL,
      updated_at INTEGER NOT NULL)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS room_message_cache(
      id TEXT PRIMARY KEY,
      room_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      display_name TEXT NOT NULL,
      body TEXT NOT NULL,
      created_at TEXT NOT NULL,
      is_me INTEGER NOT NULL DEFAULT 0)''');
  }

  static Future<Store> open() async {
    final db = await openDatabase(
      p.join(await getDatabasesPath(), 'pesa.db'),
      version: 7,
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
        await _createTogetherTables(db);
        await _createPartnerCacheTables(db);
        await _createRoomCacheTables(db);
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
        if (from < 5) {
          await _createTogetherTables(db);
        }
        if (from < 6) {
          await _createPartnerCacheTables(db);
        }
        if (from < 7) {
          await _createRoomCacheTables(db);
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

  // --- Goals / Wins (Elevate Together Phase 1) ---

  Future<List<Goal>> goals({bool includeClosed = false}) async {
    final rows = includeClosed
        ? await _db.query('goal', orderBy: 'is_main DESC, updated_at DESC')
        : await _db.query('goal',
            where: 'closed = 0', orderBy: 'is_main DESC, updated_at DESC');
    return [for (final r in rows) Goal.fromMap(r)];
  }

  Future<Goal?> goalById(String id) async {
    final rows =
        await _db.query('goal', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Goal.fromMap(rows.first);
  }

  Future<int> activeGoalCount() async {
    final rows = await _db.rawQuery(
        'SELECT COUNT(*) AS c FROM goal WHERE closed = 0');
    return (rows.first['c'] as num).toInt();
  }

  Future<void> upsertGoal(Goal g) async {
    await _db.insert('goal', g.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> setMainGoal(String id) async {
    await _db.transaction((txn) async {
      await txn.update('goal', {'is_main': 0});
      await txn.update('goal', {'is_main': 1, 'updated_at': DateTime.now().millisecondsSinceEpoch},
          where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> closeGoal(String id) async {
    await _db.update(
      'goal',
      {
        'closed': 1,
        'is_main': 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteGoal(String id) async {
    await _db.transaction((txn) async {
      await txn.delete('goal_contribution', where: 'goal_id = ?', whereArgs: [id]);
      await txn.delete('goal', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<List<GoalContribution>> contributionsFor(String goalId) async {
    final rows = await _db.query(
      'goal_contribution',
      where: 'goal_id = ?',
      whereArgs: [goalId],
      orderBy: 'time_ms DESC',
    );
    return [for (final r in rows) GoalContribution.fromMap(r)];
  }

  Future<int> contributedCents(String goalId) async {
    final rows = await _db.rawQuery(
      'SELECT COALESCE(SUM(amount_cents), 0) AS s FROM goal_contribution WHERE goal_id = ?',
      [goalId],
    );
    return (rows.first['s'] as num).toInt();
  }

  Future<Map<String, int>> contributedCentsMap() async {
    final rows = await _db.rawQuery(
      'SELECT goal_id, COALESCE(SUM(amount_cents), 0) AS s FROM goal_contribution GROUP BY goal_id',
    );
    return {
      for (final r in rows) r['goal_id'] as String: (r['s'] as num).toInt(),
    };
  }

  Future<void> addContribution(GoalContribution c) async {
    await _db.insert('goal_contribution', c.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<bool> hasContributionForTx(String goalId, String txId) async {
    final rows = await _db.query(
      'goal_contribution',
      where: 'goal_id = ? AND tx_id = ?',
      whereArgs: [goalId, txId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<List<WinEvent>> winEvents({String? type, String? dayKey}) async {
    String? where;
    List<Object?>? args;
    if (type != null && dayKey != null) {
      where = 'type = ? AND day_key = ?';
      args = [type, dayKey];
    } else if (type != null) {
      where = 'type = ?';
      args = [type];
    } else if (dayKey != null) {
      where = 'day_key = ?';
      args = [dayKey];
    }
    final rows = await _db.query('win_event',
        where: where, whereArgs: args, orderBy: 'created_at DESC');
    return [for (final r in rows) WinEvent.fromMap(r)];
  }

  Future<void> upsertWinEvent(WinEvent w) async {
    await _db.insert('win_event', w.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> dismissWin(String id) async {
    await _db.update('win_event', {'dismissed': 1},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Achievement>> achievements() async {
    final rows = await _db.query('achievement', orderBy: 'unlocked_at DESC');
    return [for (final r in rows) Achievement.fromMap(r)];
  }

  Future<bool> hasBadge(String badgeKey) async {
    final rows = await _db.query('achievement',
        where: 'badge_key = ?', whereArgs: [badgeKey], limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> unlockBadge(String badgeKey) async {
    if (await hasBadge(badgeKey)) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.insert(
      'achievement',
      {
        'id': 'ach-$badgeKey-$now',
        'badge_key': badgeKey,
        'unlocked_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  // --- Partners local cache ---

  Future<void> replacePartnershipCache(List<Map<String, Object?>> rows) async {
    await _db.transaction((txn) async {
      await txn.delete('partnership_cache');
      for (final r in rows) {
        await txn.insert('partnership_cache', r,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<List<Map<String, Object?>>> partnershipCacheRows() async {
    return _db.query('partnership_cache', orderBy: 'updated_at DESC');
  }

  Future<void> upsertPartnerReactionCache(List<Map<String, Object?>> rows) async {
    for (final r in rows) {
      await _db.insert('partner_reaction_cache', r,
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  Future<List<Map<String, Object?>>> unseenPartnerReactions() async {
    return _db.query(
      'partner_reaction_cache',
      where: 'seen = 0',
      orderBy: 'created_at ASC',
    );
  }

  Future<void> markPartnerReactionsSeen() async {
    await _db.update('partner_reaction_cache', {'seen': 1});
  }

  // --- Rooms local cache ---

  Future<void> replaceRoomCache(List<Map<String, Object?>> rows) async {
    await _db.transaction((txn) async {
      await txn.delete('room_cache');
      for (final r in rows) {
        await txn.insert('room_cache', r,
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<List<Map<String, Object?>>> roomCacheRows() async {
    return _db.query('room_cache', orderBy: 'updated_at DESC');
  }

  Future<void> upsertRoomMessageCache(List<Map<String, Object?>> rows) async {
    for (final r in rows) {
      await _db.insert('room_message_cache', r,
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<List<Map<String, Object?>>> roomMessageCache(String roomId) async {
    return _db.query(
      'room_message_cache',
      where: 'room_id = ?',
      whereArgs: [roomId],
      orderBy: 'created_at ASC',
    );
  }
}
