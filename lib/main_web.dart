import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'hosted/hosted_app.dart';

/// Entry point of the self-hosted web app (`flutter build web -t`).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The folder tree has its own right-click menu.
  await BrowserContextMenu.disableContextMenu();
  runApp(const HostedApp());
}
