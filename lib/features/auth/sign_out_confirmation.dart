import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_providers.dart';

Future<void> showSignOutConfirmation(
  BuildContext context,
  WidgetRef ref,
) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      var signingOut = false;
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Sign Out'),
          content: const Text('Are you sure you want to sign out?'),
          actions: [
            TextButton(
              onPressed: signingOut
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: signingOut
                  ? null
                  : () async {
                      setDialogState(() => signingOut = true);
                      try {
                        await ref.read(sessionProvider.notifier).signOut();
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                      } catch (e) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() => signingOut = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Could not sign out: $e')),
                        );
                      }
                    },
              child: signingOut
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Sign Out'),
            ),
          ],
        ),
      );
    },
  );
}
