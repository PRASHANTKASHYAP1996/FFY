import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart' show rootNavigatorKey;
import '../core/theme/app_palette.dart';

/// What a popup is about; decides its icon.
enum AppToastKind { error, success, info }

final RegExp _errorWords = RegExp(
  r"(fail|couldn.?t|could not|can.?t|cannot|unable|error|invalid|"
  r"not allowed|denied|please |try again|timed out|blocked you|too many|"
  r"required|missing|no internet|offline|insufficient|not enough|"
  r"unavailable|not available|expired|went wrong|wait )",
  caseSensitive: false,
);

final RegExp _successWords = RegExp(
  r"(sent|saved|copied|updated|done|approved|rejected|deleted|blocked|"
  r"unblocked|dismissed|submitted|refreshed|added|removed|followed|"
  r"thank|recorded|marked|repaired|backfilled|reported|shared|posted|"
  r"accepted|allowed|turned on|turned off|complete)",
  caseSensitive: false,
);

/// Guesses the kind from the wording when the caller does not say.
AppToastKind appToastKindFor(String message) {
  if (_errorWords.hasMatch(message)) return AppToastKind.error;
  if (_successWords.hasMatch(message)) return AppToastKind.success;
  return AppToastKind.info;
}

/// Splits "First sentence. More detail." into a title and a second line.
(String, String) appToastLines(String message) {
  final text = message.trim();
  final match = RegExp(r'^(.+?[.!?])\s+(\S.*)$', dotAll: true).firstMatch(text);
  if (match == null) return (text, '');
  var title = match.group(1)!.trim();
  if (title.endsWith('.')) title = title.substring(0, title.length - 1);
  return (title, match.group(2)!.trim());
}

OverlayEntry? _current;
Timer? _timer;

/// Shows a dark popup at the top of the screen that fades out by itself.
/// Replaces the bottom snack bar everywhere in the app.
void showAppToast(
  BuildContext? context,
  String message, {
  AppToastKind? kind,
  IconData? icon,
  VoidCallback? onTap,
  Duration duration = const Duration(seconds: 3),
}) {
  final text = message.trim();
  if (text.isEmpty) return;
  OverlayState? overlay;
  if (context != null && context.mounted) {
    overlay = Overlay.maybeOf(context, rootOverlay: true);
  }
  overlay ??= rootNavigatorKey.currentState?.overlay;
  if (overlay == null) return;

  hideAppToast();
  final visible = ValueNotifier<bool>(false);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _AppToast(
      message: text,
      kind: kind ?? appToastKindFor(text),
      icon: icon,
      visible: visible,
      onTap: () {
        hideAppToast();
        onTap?.call();
      },
    ),
  );
  _current = entry;
  overlay.insert(entry);
  WidgetsBinding.instance.addPostFrameCallback((_) => visible.value = true);
  _timer = Timer(duration, () {
    visible.value = false;
    _timer = Timer(const Duration(milliseconds: 260), () {
      if (identical(_current, entry)) hideAppToast();
    });
  });
}

/// Removes the popup right away, if one is showing.
void hideAppToast() {
  _timer?.cancel();
  _timer = null;
  final entry = _current;
  _current = null;
  if (entry != null && entry.mounted) entry.remove();
}

class _AppToast extends StatelessWidget {
  const _AppToast({
    required this.message,
    required this.kind,
    required this.visible,
    required this.onTap,
    this.icon,
  });

  final String message;
  final AppToastKind kind;
  final IconData? icon;
  final ValueNotifier<bool> visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (title, detail) = appToastLines(message);
    final color = switch (kind) {
      AppToastKind.error => const Color(0xFFEF5350),
      AppToastKind.success => const Color(0xFF4CC896),
      AppToastKind.info => const Color(0xFF8FB8F0),
    };
    final glyph = icon ??
        switch (kind) {
          AppToastKind.error => Icons.error_rounded,
          AppToastKind.success => Icons.check_circle_rounded,
          AppToastKind.info => Icons.info_rounded,
        };
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (context, shown, child) => AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: const Duration(milliseconds: 220),
            child: AnimatedSlide(
              offset: shown ? Offset.zero : const Offset(0, -0.15),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              child: child,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Material(
              type: MaterialType.transparency,
              child: GestureDetector(
                key: const ValueKey('app_toast'),
                onTap: onTap,
                child: Semantics(
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                    decoration: BoxDecoration(
                      color: AppPalette.textPrimary,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 18,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Icon(glyph, size: 22, color: color),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.25,
                                ),
                              ),
                              if (detail.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  detail,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFC8D0D4),
                                    fontSize: 13,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
