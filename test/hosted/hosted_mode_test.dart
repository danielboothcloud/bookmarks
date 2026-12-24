import 'package:bookmarks/app.dart';
import 'package:bookmarks/core/database/app_database.dart';
import 'package:bookmarks/core/database/app_database_provider.dart';
import 'package:bookmarks/core/drive/drive_auth_providers.dart';
import 'package:bookmarks/core/hosted_mode.dart';
import 'package:bookmarks/features/bookmarks/presentation/widgets/inline_add_form.dart';
import 'package:bookmarks/features/onboarding/presentation/welcome_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('hosted mode skips Drive and shows an add button',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostedModeProvider.overrideWithValue(true),
          appDatabaseProvider.overrideWithValue(db),
          // Any read of Drive state in hosted mode is a bug.
          driveAuthServiceProvider.overrideWith(
            (_) => throw StateError('Drive must not be used'),
          ),
        ],
        child: const BookmarksApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(WelcomeScreen), findsNothing);
    await tester.tap(find.byTooltip('Add bookmark'));
    await tester.pumpAndSettle();
    expect(find.byType(InlineAddForm), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Drive'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await db.close();
  });
}
