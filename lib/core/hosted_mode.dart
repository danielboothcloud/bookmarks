import 'package:flutter_riverpod/flutter_riverpod.dart';

/// True in the self-hosted web app. The server owns the library there, so
/// Google Drive sync and its sign-in gate do not apply.
final hostedModeProvider = Provider<bool>((_) => false);
