import 'dart:async';

import 'package:drift/drift.dart' show DatabaseConnection;
// ignore: experimental_member_use -- one build always ships both ends.
import 'package:drift/remote.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../app.dart';
import '../core/database/app_database.dart';
import '../core/database/app_database_provider.dart';
import '../core/hosted_mode.dart';
import '../core/remote_channel.dart';
import '../core/theme/app_theme.dart';
import '../features/bookmarks/application/bookmark_providers.dart';
import '../features/bookmarks/data/remote_metadata_fetch_service.dart';
import 'connection_lost_screen.dart';

/// Runs the shared UI against the library on the server.
///
/// When the socket drops, it reloads the page once the server answers. A
/// reload also picks up a new client after an upgrade, and lets an auth
/// proxy show its sign-in page.
class HostedApp extends StatefulWidget {
  const HostedApp({super.key});

  @override
  State<HostedApp> createState() => _HostedAppState();
}

class _HostedAppState extends State<HostedApp> {
  static const _retryInterval = Duration(seconds: 3);

  AppDatabase? _database;
  bool _lost = false;

  @override
  void initState() {
    super.initState();
    unawaited(_connect());
  }

  Future<void> _connect() async {
    final page = Uri.base;
    final socket = WebSocketChannel.connect(
      page.resolve('db').replace(scheme: page.isScheme('https') ? 'wss' : 'ws'),
    );
    try {
      await socket.ready;
      final DatabaseConnection connection =
          await connectToRemoteAndInitialize(driftJsonChannel(socket));
      final database = AppDatabase(connection);
      await database.customSelect('SELECT 1').getSingle();
      setState(() => _database = database);
      await socket.sink.done;
    } catch (error) {
      debugPrint('Database connection failed: $error');
    }
    setState(() => _lost = true);
    await _reloadWhenReachable();
  }

  Future<void> _reloadWhenReachable() async {
    while (true) {
      await Future<void>.delayed(_retryInterval);
      try {
        final response = await http.get(Uri.base.resolve('healthz'));
        if (response.statusCode == 200) return _reload();
      } catch (_) {
        // Still offline.
      }
    }
  }

  void _reload() => web.window.location.reload();

  @override
  Widget build(BuildContext context) {
    final database = _database;
    if (_lost) {
      return MaterialApp(
        title: 'Bookmarks',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(),
        home: ConnectionLostScreen(onReload: _reload),
      );
    }
    if (database == null) return const SizedBox.shrink();
    return ProviderScope(
      overrides: [
        hostedModeProvider.overrideWithValue(true),
        appDatabaseProvider.overrideWithValue(database),
        metadataFetchServiceProvider.overrideWithValue(
          RemoteMetadataFetchService(Uri.base.resolve('api/metadata')),
        ),
      ],
      child: const BookmarksApp(),
    );
  }
}
