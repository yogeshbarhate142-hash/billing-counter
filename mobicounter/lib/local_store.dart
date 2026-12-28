import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Local cache and outbox. The phone keeps the latest downloaded records,
/// so the shop can still browse products and customers during network loss.
class LocalStore {
  LocalStore._();
  static final LocalStore instance = LocalStore._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final root = await getDatabasesPath();
    _db = await openDatabase(
      p.join(root, 'mobicounter_local.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE cache (cache_key TEXT PRIMARY KEY, payload TEXT NOT NULL, updated_at TEXT NOT NULL)');
        await db.execute('CREATE TABLE outbox (id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, payload TEXT NOT NULL, created_at TEXT NOT NULL, synced INTEGER NOT NULL DEFAULT 0)');
      },
    );
    return _db!;
  }

  Future<void> saveCache(String key, dynamic value) async {
    final db = await database;
    await db.insert('cache', {
      'cache_key': key,
      'payload': jsonEncode(value),
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<dynamic> readCache(String key) async {
    final db = await database;
    final rows = await db.query('cache', where: 'cache_key=?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    try { return jsonDecode(rows.first['payload'] as String); } catch (_) { return null; }
  }

  Future<void> queue(String kind, Map<String, dynamic> payload) async {
    final db = await database;
    await db.insert('outbox', {
      'kind': kind,
      'payload': jsonEncode(payload),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, Object?>>> pending() async {
    final db = await database;
    return db.query('outbox', where: 'synced=0', orderBy: 'id');
  }
}
