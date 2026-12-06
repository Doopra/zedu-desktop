import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zedu/core/core.dart';

/// One message as the store keeps it: its id, when it was sent, and the
/// server's JSON for it, unchanged.
class StoredMessage {
  const StoredMessage({
    required this.id,
    required this.createdAt,
    required this.json,
  });

  final String id;

  /// When the message was sent, in UTC. Orders the history.
  final DateTime createdAt;

  final Map<String, dynamic> json;
}

/// What the store knows about one conversation's history.
class StoredConversation {
  const StoredConversation({
    required this.conversationId,
    required this.kind,
    required this.messageCount,
    required this.syncedAt,
    required this.pagesStored,
    required this.hasOlder,
  });

  final String conversationId;

  /// `dm` or `channel`.
  final String kind;
  final int messageCount;

  /// When the newest page was last saved from the server.
  final DateTime? syncedAt;

  /// How many pages, counting from the newest, have been saved.
  final int pagesStored;

  /// Whether the server has older messages than the ones stored.
  final bool hasOlder;
}

/// A local copy of every message history this user has loaded, so a
/// conversation opens at once and shows something while offline.
///
/// SQLite, one database file per signed-in user. Messages are kept as the
/// server's JSON, keyed by conversation and message id, and ordered by their
/// send time. The server stays the source of truth: each newest page fetched
/// replaces what the store held for that span, so edits and deletions made
/// elsewhere are picked up.
///
/// Calls are synchronous and quick (indexed reads and writes of one page);
/// [changes] reports which conversation changed.
class MessageStore {
  MessageStore._(this._db, this.path) {
    _db.execute('PRAGMA foreign_keys = ON');
    _migrate();
  }

  /// Opens (creating if needed) the store at [path]. Two processes may share
  /// it, e.g. the app and a `--cli` run.
  factory MessageStore.open(String path) {
    File(path).parent.createSync(recursive: true);
    final db = sqlite3.open(path);
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA busy_timeout = 5000');
    return MessageStore._(db, path);
  }

  /// A store that lives in memory only, for tests.
  factory MessageStore.inMemory() =>
      MessageStore._(sqlite3.openInMemory(), null);

  final Database _db;

  /// The database file, or null for an in-memory store.
  final String? path;

  /// The most messages kept per conversation; older ones are dropped and
  /// reloaded from the server when scrolled to.
  static const maxMessagesPerConversation = 5000;

  static const _schemaVersion = 1;

  final _changes = StreamController<String>.broadcast();
  bool _closed = false;

  /// The id of each conversation whose stored messages changed.
  Stream<String> get changes => _changes.stream;

  void _migrate() {
    final version = _db.userVersion;
    if (version >= _schemaVersion) return;
    _db.execute('''
      CREATE TABLE IF NOT EXISTS messages (
        conversation_id TEXT NOT NULL,
        id TEXT NOT NULL,
        created_at TEXT NOT NULL,
        json TEXT NOT NULL,
        PRIMARY KEY (conversation_id, id)
      ) WITHOUT ROWID
    ''');
    _db.execute('''
      CREATE INDEX IF NOT EXISTS messages_by_time
        ON messages (conversation_id, created_at DESC, id DESC)
    ''');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS conversations (
        conversation_id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        synced_at TEXT,
        pages_stored INTEGER NOT NULL DEFAULT 0,
        has_older INTEGER NOT NULL DEFAULT 1
      )
    ''');
    _db.userVersion = _schemaVersion;
  }

  /// The stored messages of [conversationId], newest first, at most [limit].
  List<Map<String, dynamic>> messages(String conversationId, {int? limit}) {
    final rows = _db.select(
      'SELECT json FROM messages WHERE conversation_id = ? '
      'ORDER BY created_at DESC, id DESC LIMIT ?',
      [conversationId, limit ?? -1],
    );
    return [
      for (final row in rows)
        Map<String, dynamic>.from(jsonDecode(row['json'] as String) as Map),
    ];
  }

  /// Saves the newest page of [conversationId] as fetched from the server,
  /// newest first.
  ///
  /// The page is the truth for the span it covers: a stored message sent
  /// within that span that the page lacks was deleted, and is removed. When
  /// the server has nothing older ([hasOlder] false), the span is the whole
  /// history. An empty page proves nothing (a failed or partial answer looks
  /// the same), so it removes nothing.
  void saveNewestPage(
    String conversationId,
    String kind,
    List<StoredMessage> page, {
    required bool hasOlder,
  }) {
    _write(conversationId, () {
      _upsert(conversationId, page);
      if (page.isNotEmpty) {
        // With nothing older on the server, the page is the whole history.
        final oldest = !hasOlder
            ? ''
            : page
                  .map((m) => _time(m.createdAt))
                  .reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
        final ids = page.map((m) => m.id).toList();
        _db.execute(
          'DELETE FROM messages WHERE conversation_id = ? AND created_at >= ? '
          'AND id NOT IN (${List.filled(ids.length, '?').join(',')})',
          [conversationId, oldest, ...ids],
        );
      }
      _db.execute(
        'INSERT INTO conversations '
        '(conversation_id, kind, synced_at, pages_stored, has_older) '
        'VALUES (?, ?, ?, 1, ?) '
        'ON CONFLICT (conversation_id) DO UPDATE SET kind = excluded.kind, '
        'synced_at = excluded.synced_at, '
        'pages_stored = MAX(pages_stored, 1), '
        // Older pages already stored keep their own answer.
        'has_older = CASE WHEN pages_stored > 1 THEN has_older '
        'ELSE excluded.has_older END',
        [conversationId, kind, _time(DateTime.now()), if (hasOlder) 1 else 0],
      );
    });
  }

  /// Saves an older page ([pageNumber] counts from the newest, 1) fetched
  /// while scrolling back.
  void saveOlderPage(
    String conversationId,
    String kind,
    List<StoredMessage> page, {
    required int pageNumber,
    required bool hasOlder,
  }) {
    _write(conversationId, () {
      _upsert(conversationId, page);
      _db.execute(
        'INSERT INTO conversations '
        '(conversation_id, kind, pages_stored, has_older) VALUES (?, ?, ?, ?) '
        'ON CONFLICT (conversation_id) DO UPDATE SET '
        'pages_stored = MAX(pages_stored, excluded.pages_stored), '
        'has_older = CASE WHEN excluded.pages_stored >= pages_stored '
        'THEN excluded.has_older ELSE has_older END',
        [conversationId, kind, pageNumber, if (hasOlder) 1 else 0],
      );
      _prune(conversationId);
    });
  }

  /// Replaces one stored message, e.g. after it was edited here.
  void saveMessage(String conversationId, StoredMessage message) {
    _write(conversationId, () => _upsert(conversationId, [message]));
  }

  /// Removes one message, e.g. after it was deleted here.
  void deleteMessage(String conversationId, String id) {
    _write(conversationId, () {
      _db.execute('DELETE FROM messages WHERE conversation_id = ? AND id = ?', [
        conversationId,
        id,
      ]);
    });
  }

  /// Forgets everything stored for [conversationId].
  void clearConversation(String conversationId) {
    _write(conversationId, () {
      _db.execute('DELETE FROM messages WHERE conversation_id = ?', [
        conversationId,
      ]);
      _db.execute('DELETE FROM conversations WHERE conversation_id = ?', [
        conversationId,
      ]);
    });
  }

  /// What is stored for [conversationId], or null when nothing is.
  StoredConversation? conversation(String conversationId) => _conversations(
    'WHERE c.conversation_id = ?',
    [conversationId],
  ).firstOrNull;

  /// Every conversation with stored messages, most recently synced first.
  List<StoredConversation> conversations() => _conversations('', const []);

  List<StoredConversation> _conversations(String where, List<Object?> args) {
    final rows = _db.select('''
      SELECT c.conversation_id, c.kind, c.synced_at, c.pages_stored,
             c.has_older,
             (SELECT COUNT(*) FROM messages m
               WHERE m.conversation_id = c.conversation_id) AS message_count
        FROM conversations c $where
       ORDER BY c.synced_at DESC
    ''', args);
    return [
      for (final row in rows)
        StoredConversation(
          conversationId: row['conversation_id'] as String,
          kind: row['kind'] as String,
          messageCount: row['message_count'] as int,
          syncedAt: DateTime.tryParse(row['synced_at'] as String? ?? ''),
          pagesStored: row['pages_stored'] as int,
          hasOlder: (row['has_older'] as int) != 0,
        ),
    ];
  }

  /// The number of stored messages in all conversations.
  int get messageCount =>
      _db.select('SELECT COUNT(*) AS n FROM messages').first['n'] as int;

  /// Closes the database. The store can't be used afterwards.
  void close() {
    if (_closed) return;
    _closed = true;
    _db.close();
    unawaited(_changes.close());
  }

  /// Deletes the database file at [path] and its WAL files. The store using
  /// it must be closed first.
  static void deleteFiles(String path) {
    for (final suffix in const ['', '-wal', '-shm']) {
      final file = File('$path$suffix');
      if (file.existsSync()) file.deleteSync();
    }
  }

  void _write(String conversationId, void Function() body) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      body();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    if (!_changes.isClosed) _changes.add(conversationId);
  }

  void _upsert(String conversationId, List<StoredMessage> page) {
    if (page.isEmpty) return;
    final statement = _db.prepare(
      'INSERT INTO messages (conversation_id, id, created_at, json) '
      'VALUES (?, ?, ?, ?) ON CONFLICT (conversation_id, id) DO UPDATE SET '
      'created_at = excluded.created_at, json = excluded.json',
    );
    try {
      for (final message in page) {
        statement.execute([
          conversationId,
          message.id,
          _time(message.createdAt),
          jsonEncode(message.json),
        ]);
      }
    } finally {
      statement.close();
    }
  }

  void _prune(String conversationId) {
    _db.execute(
      'DELETE FROM messages WHERE conversation_id = ? AND id IN ('
      'SELECT id FROM messages WHERE conversation_id = ? '
      'ORDER BY created_at DESC, id DESC LIMIT -1 OFFSET ?)',
      [conversationId, conversationId, maxMessagesPerConversation],
    );
  }

  /// Times are stored as UTC ISO-8601 text, which sorts in time order.
  static String _time(DateTime time) => time.toUtc().toIso8601String();
}
