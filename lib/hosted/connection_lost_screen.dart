import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';

class ConnectionLostScreen extends StatelessWidget {
  const ConnectionLostScreen({required this.onReload, super.key});

  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceContent,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Connection lost. Reconnecting…'),
            const SizedBox(height: AppSpacing.md),
            FilledButton(onPressed: onReload, child: const Text('Reload')),
          ],
        ),
      ),
    );
  }
}
