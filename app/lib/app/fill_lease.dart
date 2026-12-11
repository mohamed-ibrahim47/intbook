import '../data/repository.dart';

/// One fill at a time across isolates: the app and the WorkManager job share the database, so a
/// settings row `fill_lock = <owner>|<expiry>` says who is filling. An expired lease (a crashed
/// run) is taken over.
class FillLease {
  FillLease(this.repo, {this.ttl = const Duration(minutes: 15)});

  final Repository repo;
  final Duration ttl;

  static const _key = 'fill_lock';

  Future<bool> acquire(String owner, DateTime now, {bool force = false}) => repo.db.transaction((tx) async {
        final rows = await tx.query('settings', columns: ['value'], where: 'key = ?', whereArgs: [_key]);
        if (rows.isNotEmpty && !force) {
          final parts = (rows.single['value'] as String).split('|');
          final until = parts.length == 2 ? DateTime.tryParse(parts[1]) : null;
          if (parts.first != owner && until != null && until.isAfter(now)) return false;
        }
        await tx.rawInsert('INSERT OR REPLACE INTO settings(key, value) VALUES(?, ?)',
            [_key, '$owner|${now.add(ttl).toUtc().toIso8601String()}']);
        return true;
      });

  Future<void> release(String owner) =>
      repo.db.delete('settings', where: "key = ? AND value LIKE ?", whereArgs: [_key, '$owner|%']);
}
