import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_palette.dart';

const String _askedKey = 'full_screen_call_prompt_shown';

/// Asks once, after sign-in, whether calls may ring on the full screen.
/// Never opens phone settings on its own; only when the person taps Allow.
Future<void> maybeAskFullScreenCalls(BuildContext context) async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_askedKey) == true) return;
    final canUse = await FlutterCallkitIncoming.canUseFullScreenIntent();
    if (canUse == true) {
      await prefs.setBool(_askedKey, true);
      return;
    }
    await prefs.setBool(_askedKey, true);
    if (!context.mounted) return;
    final allow = await showFullScreenCallSheet(context);
    if (allow == true) {
      await FlutterCallkitIncoming.requestFullIntentPermission();
    }
  } catch (e) {
    debugPrint('Full screen call prompt failed: ${e.runtimeType}');
  }
}

/// The "Don't miss a call" sheet. Returns true for Allow.
Future<bool?> showFullScreenCallSheet(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppPalette.card,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        key: const ValueKey('full_screen_call_sheet'),
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircleAvatar(
              radius: 28,
              backgroundColor: AppPalette.blueTint,
              child: Icon(
                Icons.ring_volume_rounded,
                color: AppPalette.blue,
                size: 30,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Don\u2019t miss a call',
              style: TextStyle(
                color: AppPalette.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Allow Friendify to show incoming calls on your full screen, '
              'even when your phone is locked.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppPalette.textSecondary,
                fontSize: 14,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'You can change this anytime in phone settings.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppPalette.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      key: const ValueKey('full_screen_call_not_now'),
                      onPressed: () => Navigator.pop(sheetContext, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppPalette.blue,
                        side: const BorderSide(
                            color: AppPalette.blue, width: 1.5),
                        shape: const StadiumBorder(),
                      ),
                      child: const Text(
                        'Not now',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: FilledButton(
                      key: const ValueKey('full_screen_call_allow'),
                      onPressed: () => Navigator.pop(sheetContext, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppPalette.blue,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text(
                        'Allow',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
