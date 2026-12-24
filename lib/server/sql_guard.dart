import 'package:drift/drift.dart';

/// Limits what a browser can run over the database socket.
///
/// The hosted app has no login, so without this a client could use ATTACH
/// or VACUUM INTO to touch other files, or change the schema.
class SqlGuard extends QueryInterceptor {
  SqlGuard({required this.schemaVersion});

  final int schemaVersion;

  static final _allowed =
      RegExp(r'^\s*(SELECT|INSERT|UPDATE|DELETE|WITH)\b', caseSensitive: false);
  static final _trailingSemicolon = RegExp(r';\s*$');

  /// Values are always bound, so a remaining `;` means a second statement.
  static void check(String sql) {
    if (!_allowed.hasMatch(sql) ||
        sql.replaceFirst(_trailingSemicolon, '').contains(';')) {
      throw ArgumentError('Statement is not allowed');
    }
  }

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) {
    if (user.schemaVersion != schemaVersion) {
      throw StateError('Client is out of date, reload the page');
    }
    return executor.ensureOpen(_GuardedUser(user, this));
  }

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) =>
      throw ArgumentError('Custom statements are not allowed');

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) {
    statements.statements.forEach(check);
    return super.runBatched(executor, statements);
  }

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    check(statement);
    return super.runInsert(executor, statement, args);
  }

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    check(statement);
    return super.runUpdate(executor, statement, args);
  }

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    check(statement);
    return super.runDelete(executor, statement, args);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    check(statement);
    return super.runSelect(executor, statement, args);
  }
}

/// `beforeOpen` hands clients a raw executor, so it needs the guard too.
class _GuardedUser implements QueryExecutorUser {
  _GuardedUser(this._inner, this._guard);

  final QueryExecutorUser _inner;
  final SqlGuard _guard;

  @override
  int get schemaVersion => _inner.schemaVersion;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) =>
      _inner.beforeOpen(executor.interceptWith(_guard), details);
}
