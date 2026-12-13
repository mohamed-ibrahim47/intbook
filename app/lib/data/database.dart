import 'package:sqflite/sqflite.dart';

/// The schema version. To change the schema after release: bump this, add the step to
/// [intbookMigrations] under the new number, and change `onCreate` so new installs match.
const intbookDbVersion = 1;

/// One schema step, run inside the open's transaction.
typedef Migration = Future<void> Function(Transaction tx);

/// Upgrade steps keyed by the version they lead to (2 = from 1 to 2).
final Map<int, Migration> intbookMigrations = {};

/// Opens (and on first run creates) the app database. Tests pass `inMemoryDatabasePath`
/// after setting `databaseFactory = databaseFactoryFfi`. An older library is upgraded step by step;
/// one from a newer app is refused (never wiped).
Future<Database> openIntbookDb(String path, {int version = intbookDbVersion, Map<int, Migration>? migrations}) => openDatabase(
      path,
      version: version,
      // Foreign keys go on only after create/upgrade (SQLite ignores the pragma inside the open's
      // transaction): a migration that rebuilds a table (new table, copy, DROP, rename) must not fire
      // ON DELETE CASCADE and wipe the child rows.
      onOpen: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onUpgrade: (db, from, to) async {
        final steps = migrations ?? intbookMigrations;
        for (var v = from + 1; v <= to; v++) {
          final step = steps[v];
          if (step == null) throw StateError('No database migration to version $v.');
          await db.transaction(step);
        }
        final broken = await db.rawQuery('PRAGMA foreign_key_check');
        if (broken.isNotEmpty) throw StateError('Database migration to version $to left ${broken.length} broken references.');
      },
      onDowngrade: (db, from, to) => throw StateError('This library was made by a newer IntBook. Update the app.'),
      onCreate: (db, _) async {
        final b = db.batch();
        b.execute('''CREATE TABLE books(
          id TEXT PRIMARY KEY, title TEXT NOT NULL, format TEXT NOT NULL, file_path TEXT NOT NULL,
          added_at TEXT NOT NULL,
          status TEXT NOT NULL CHECK (status IN ('importing','mapping','ready')),
          paused INTEGER NOT NULL DEFAULT 0)''');
        b.execute('''CREATE TABLE units(
          book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE, idx INTEGER NOT NULL,
          chapter INTEGER NOT NULL, label TEXT NOT NULL, text TEXT NOT NULL, PRIMARY KEY(book_id, idx))''');
        b.execute('''CREATE TABLE chapters(
          book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE, idx INTEGER NOT NULL,
          title TEXT NOT NULL, first_unit INTEGER NOT NULL, last_unit INTEGER NOT NULL,
          mapped INTEGER NOT NULL DEFAULT 0, skipped INTEGER NOT NULL DEFAULT 0,
          failures INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(book_id, idx))''');
        b.execute('''CREATE TABLE concepts(
          id TEXT PRIMARY KEY, book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
          key TEXT NOT NULL, name TEXT NOT NULL, summary TEXT NOT NULL, UNIQUE(book_id, key))''');
        b.execute('''CREATE TABLE concept_units(
          concept_id TEXT NOT NULL REFERENCES concepts(id) ON DELETE CASCADE, unit INTEGER NOT NULL,
          PRIMARY KEY(concept_id, unit))''');
        b.execute('''CREATE TABLE concept_prereq_names(
          concept_id TEXT NOT NULL REFERENCES concepts(id) ON DELETE CASCADE, prereq_key TEXT NOT NULL,
          PRIMARY KEY(concept_id, prereq_key))''');
        b.execute('''CREATE TABLE usage(
          provider TEXT NOT NULL, model TEXT NOT NULL, window_start TEXT NOT NULL,
          requests INTEGER NOT NULL DEFAULT 0, input_tokens INTEGER NOT NULL DEFAULT 0,
          output_tokens INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(provider, model, window_start))''');
        b.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
        b.execute('''CREATE TABLE posts(
          id TEXT PRIMARY KEY, concept_id TEXT NOT NULL, book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
          kind TEXT NOT NULL, status TEXT NOT NULL CHECK (status IN ('ready','seen','held','dropped','flagged')),
          json TEXT NOT NULL, created_at TEXT NOT NULL, saved INTEGER NOT NULL DEFAULT 0, saved_at TEXT)''');
        b.execute('CREATE TABLE flags(post_id TEXT NOT NULL, note TEXT NOT NULL, at TEXT NOT NULL)');
        b.execute('CREATE INDEX posts_status ON posts(status, kind, created_at)');
        b.execute('CREATE TABLE seen_concepts(concept_id TEXT PRIMARY KEY, at TEXT NOT NULL)');
        // Leitner state per concept; due NULL = finished (passed the 14-day check).
        b.execute('CREATE TABLE quiz_state(concept_id TEXT PRIMARY KEY, box INTEGER NOT NULL, due TEXT, passed INTEGER NOT NULL DEFAULT 0)');
        b.execute('CREATE TABLE concept_links(a TEXT NOT NULL, b TEXT NOT NULL, PRIMARY KEY(a, b))');
        await b.commit(noResult: true);
      },
    );
