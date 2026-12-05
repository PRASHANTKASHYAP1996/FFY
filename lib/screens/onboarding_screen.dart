import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_palette.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_type.dart';
import '../widgets/friendify_mark.dart';
import '../widgets/ui/app_ui.dart';
import 'auth_screen.dart';

/// First-launch welcome. One fixed screen: what Friendify is, then either
/// "Get started" (opens sign up) or "I already have an account" (log in).
/// Profile details are asked after the account exists, in QuickSetupScreen.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  static const String prefKey = 'onboarding_done';

  static Future<bool> isDone() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(prefKey) ?? false;
  }

  static Future<void> markDone() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(prefKey, true);
  }

  Future<void> _continue(BuildContext context, {required bool signUp}) async {
    AuthScreen.openNextIn(signUp: signUp);
    await markDone();
    if (!context.mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppPalette.overlayLight,
      child: Scaffold(
        backgroundColor: AppPalette.pageBg,
        body: Stack(
          children: [
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AppBackdrop(height: 460),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxHeight < 640;
                  return SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: ConstrainedBox(
                      constraints:
                          BoxConstraints(minHeight: constraints.maxHeight),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: 460,
                            minHeight: constraints.maxHeight,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpace.gutter,
                              AppSpace.lg,
                              AppSpace.gutter,
                              AppSpace.lg,
                            ),
                            child: IntrinsicHeight(
                              child: Column(
                                children: [
                                  const Spacer(flex: 3),
                                  FriendifyMark(
                                    size: compact ? 72 : 96,
                                    semanticLabel: 'Friendify',
                                  ),
                                  const SizedBox(height: AppSpace.lg),
                                  const Text('Friendify',
                                      style: AppType.display),
                                  const SizedBox(height: AppSpace.sm),
                                  const Text(
                                    'Someone to talk to,\n'
                                    'whenever you need it.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 18,
                                      height: 1.4,
                                      fontWeight: FontWeight.w500,
                                      color: AppPalette.textSecondary,
                                    ),
                                  ),
                                  SizedBox(
                                    height: compact
                                        ? AppSpace.xl
                                        : AppSpace.section,
                                  ),
                                  const _Point(
                                    icon: Icons.lock_outline_rounded,
                                    text: 'Private voice calls',
                                  ),
                                  const _Point(
                                    icon: Icons.people_outline_rounded,
                                    text: 'Real people who listen',
                                  ),
                                  const _Point(
                                    icon: Icons.translate_rounded,
                                    text: 'In your language',
                                  ),
                                  const Spacer(flex: 4),
                                  AppPrimaryButton(
                                    key: const ValueKey(
                                        'welcome_get_started_button'),
                                    label: 'Get started',
                                    onPressed: () =>
                                        _continue(context, signUp: true),
                                  ),
                                  const SizedBox(height: AppSpace.sm),
                                  TextButton(
                                    key: const ValueKey(
                                        'welcome_have_account_button'),
                                    onPressed: () =>
                                        _continue(context, signUp: false),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 48),
                                    ),
                                    child: const Text(
                                      'I already have an account',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconTile(icon: icon, size: 34),
          const SizedBox(width: AppSpace.md),
          SizedBox(
            width: 190,
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: AppPalette.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
