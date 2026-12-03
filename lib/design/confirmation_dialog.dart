import 'package:flutter/material.dart';

import '/flutter_flow/internationalization.dart';
import 'screen_heading.dart';

Future<bool> showMTaxiConfirmation(
  BuildContext context, {
  required IconData icon,
  required String section,
  required String title,
  required String description,
  required String action,
  bool destructive = false,
}) async {
  final cancel = FFLocalizations.of(context)
      .getVariableText(ruText: 'Отмена', kkText: 'Бас тарту');
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final colors = Theme.of(dialogContext).colorScheme;
          return AlertDialog(
            scrollable: true,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MTaxiScreenHeading(
                  icon: icon,
                  section: section,
                  title: title,
                  description: description,
                ),
                const SizedBox(height: 14),
                FilledButton(
                  style: destructive
                      ? FilledButton.styleFrom(
                          backgroundColor: colors.error,
                          foregroundColor: colors.onError,
                        )
                      : null,
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(action),
                ),
                OutlinedButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: Text(cancel),
                ),
              ],
            ),
          );
        },
      ) ??
      false;
}
