// Friendify shared UI pieces. Screens compose these instead of hand-building
// buttons, headers and empty states, so every screen aligns the same way.
import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';
import '../friendify_mark.dart';

/// Soft page backdrop: a jade wash at the top with faint lavender and sand
/// glows. Gives screens depth without competing with content.
class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key, this.height = 380});

  final double height;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [AppPalette.blueWash, AppPalette.pageBg],
                  ),
                ),
              ),
            ),
            Positioned(
              top: -90,
              right: -70,
              child: _glow(260, AppPalette.lavender),
            ),
            Positioned(
              top: 40,
              left: -110,
              child: _glow(240, AppPalette.sand),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _glow(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color.withValues(alpha: 0.85), color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}

/// The brand mark on a raised white tile. Used for hero moments.
class BrandBadge extends StatelessWidget {
  const BrandBadge({super.key, this.size = 92});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: AppPalette.softShadow,
      ),
      child: FriendifyMark(size: size * 0.62, semanticLabel: 'Friendify'),
    );
  }
}

/// Full-width primary action. One per screen.
class AppPrimaryButton extends StatelessWidget {
  const AppPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.control + 2),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: AppPalette.blue.withValues(alpha: 0.26),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ]
            : const [],
      ),
      child: SizedBox(
        width: double.infinity,
        height: AppSize.buttonLarge,
        child: FilledButton(
          onPressed: loading ? null : onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: AppPalette.blue,
            foregroundColor: Colors.white,
            disabledBackgroundColor: AppPalette.blue.withValues(alpha: 0.55),
            disabledForegroundColor: Colors.white,
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.control + 2),
            ),
          ),
          child: loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 20),
                      const SizedBox(width: AppSpace.sm),
                    ],
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Title with optional helper line and trailing action, above a group.
class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppType.h2),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!, style: AppType.bodySmall),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Centered empty state: icon, title, one sentence, optional action.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                color: AppPalette.blueTint,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 30, color: AppPalette.blue),
            ),
            const SizedBox(height: 18),
            Text(title, textAlign: TextAlign.center, style: AppType.h2),
            const SizedBox(height: 6),
            Text(body, textAlign: TextAlign.center, style: AppType.body),
            if (action != null) ...[
              const SizedBox(height: AppSpace.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Grey placeholder shapes shown while a list loads, so the screen keeps
/// its layout instead of showing a lone spinner or a false "nothing yet".
const Color _skeletonGrey = Color(0xFFEAE5DF);

Widget _skeletonBar(double width, [double height = 7]) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: _skeletonGrey,
        borderRadius: BorderRadius.circular(height / 2),
      ),
    );

enum AppSkeletonKind { row, person, post }

/// One placeholder card: a list row, a person card or a feed post.
class AppSkeletonCard extends StatelessWidget {
  const AppSkeletonCard({super.key, this.kind = AppSkeletonKind.row});

  final AppSkeletonKind kind;

  @override
  Widget build(BuildContext context) {
    final avatar = kind == AppSkeletonKind.person ? 40.0 : 32.0;
    final head = Row(
      children: [
        Container(
          width: avatar,
          height: avatar,
          decoration: const BoxDecoration(
            color: _skeletonGrey,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _skeletonBar(90, 10),
              const SizedBox(height: 8),
              _skeletonBar(kind == AppSkeletonKind.person ? 130 : 110),
            ],
          ),
        ),
        if (kind == AppSkeletonKind.row) _skeletonBar(44, 10),
      ],
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.all(kind == AppSkeletonKind.row ? 14 : 16),
      decoration: AppPalette.cardDecoration(radius: AppRadius.card),
      clipBehavior: Clip.antiAlias,
      child: switch (kind) {
        AppSkeletonKind.row => head,
        AppSkeletonKind.person => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              head,
              const SizedBox(height: 16),
              Row(
                children: [
                  _skeletonBar(150),
                  const Spacer(),
                  _skeletonBar(70, 20),
                ],
              ),
            ],
          ),
        AppSkeletonKind.post => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              head,
              const SizedBox(height: 14),
              AspectRatio(
                aspectRatio: 4 / 3,
                child: Container(color: _skeletonGrey),
              ),
              const SizedBox(height: 14),
              _skeletonBar(260),
              const SizedBox(height: 8),
              _skeletonBar(190),
            ],
          ),
      },
    );
  }
}

/// A few placeholder cards in a column, for use inside a scrolling page.
class AppSkeletonCards extends StatelessWidget {
  const AppSkeletonCards({
    super.key,
    this.count = 3,
    this.kind = AppSkeletonKind.row,
  });

  final int count;
  final AppSkeletonKind kind;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading',
      excludeSemantics: true,
      child: Column(
        children: [
          for (var i = 0; i < count; i++) AppSkeletonCard(kind: kind),
        ],
      ),
    );
  }
}

/// A full-height placeholder list, used in place of a loading spinner.
class AppSkeletonList extends StatelessWidget {
  const AppSkeletonList({
    super.key,
    this.count = 6,
    this.kind = AppSkeletonKind.row,
    this.padding = const EdgeInsets.fromLTRB(
        AppSpace.gutter, AppSpace.md, AppSpace.gutter, AppSpace.md),
  });

  final int count;
  final AppSkeletonKind kind;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      children: [AppSkeletonCards(count: count, kind: kind)],
    );
  }
}

/// Shown when a list could not load: cloud icon, short title, and Retry.
class AppErrorState extends StatelessWidget {
  const AppErrorState({
    super.key,
    required this.title,
    required this.onRetry,
    this.body = 'Check your connection and try again.',
  });

  final String title;
  final String body;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(
      icon: Icons.cloud_off_rounded,
      title: title,
      body: body,
      action: FilledButton.icon(
        key: const ValueKey('error_retry'),
        onPressed: onRetry,
        style: FilledButton.styleFrom(
          backgroundColor: AppPalette.blue,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: const Icon(Icons.refresh_rounded, size: 18),
        label: const Text(
          'Retry',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

/// Grows the touch area of a small control to [minHeight] (48 by default)
/// without changing how the control looks. The control keeps its own ripple.
class AppTapArea extends StatelessWidget {
  const AppTapArea({
    super.key,
    required this.onTap,
    required this.child,
    this.minHeight = 48,
  });

  final VoidCallback? onTap;
  final Widget child;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    // One merged node the size of the whole touch area, so screen readers
    // and tap-size checks see the bigger area with the control's own label.
    return MergeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        excludeFromSemantics: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Align(widthFactor: 1, heightFactor: 1, child: child),
        ),
      ),
    );
  }
}

/// Rounded icon tile used at the start of rows.
class AppIconTile extends StatelessWidget {
  const AppIconTile({
    super.key,
    required this.icon,
    this.background = AppPalette.blueTint,
    this.foreground = AppPalette.blue,
    this.size = AppSize.iconTile,
  });

  final IconData icon;
  final Color background;
  final Color foreground;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.tile),
      ),
      child: Icon(icon, size: size * 0.5, color: foreground),
    );
  }
}

/// Asks the person to confirm an action. Returns true only if they confirm.
Future<bool> showAppConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool danger = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppPalette.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.hero),
      ),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      title: Text(title, style: AppType.h2),
      content: Text(body, style: AppType.body),
      actions: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(cancelLabel, maxLines: 1),
                ),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: FilledButton(
                style: danger
                    ? FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFC8363B),
                      )
                    : null,
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(confirmLabel, maxLines: 1),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
  return result ?? false;
}
