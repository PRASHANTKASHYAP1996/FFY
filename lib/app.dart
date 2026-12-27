import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'core/theme/app_palette.dart';
import 'core/theme/app_type.dart';
import 'repositories/user_repository.dart';
import 'screens/age_gate_screen.dart';
import 'screens/auth_screen.dart';
import 'screens/main_shell_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/quick_setup_screen.dart';
import 'services/app_log.dart';
import 'services/call_manager.dart';
import 'widgets/friendify_mark.dart';
import 'widgets/offline_banner.dart';
import 'shared/full_screen_call_prompt.dart';
import 'shared/safe_sign_out.dart';
import 'shared/models/app_user_model.dart';
import 'widgets/incoming_call_overlay.dart';

final GlobalKey<ScaffoldMessengerState> rootMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

class FriendifyApp extends StatelessWidget {
  const FriendifyApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = AppPalette.blue;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
      surface: AppPalette.card,
      onSurface: AppPalette.textPrimary,
    );

    // Poppins ships inside the app (assets/fonts), so text renders in the
    // brand typeface from the first frame, with or without a network.
    const fontFamily = AppType.family;

    final baseTheme = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppPalette.pageBg,
      splashFactory: InkRipple.splashFactory,
      fontFamily: fontFamily,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return MaterialApp(
      title: 'Friendify',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: rootMessengerKey,
      navigatorKey: rootNavigatorKey,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final clampedTextScaler = media.textScaler.clamp(
          minScaleFactor: 0.9,
          maxScaleFactor: 1.4,
        );

        return MediaQuery(
          data: media.copyWith(textScaler: clampedTextScaler),
          child: WithForegroundTask(
            child: Stack(
              children: [
                OfflineBanner(child: child ?? const SizedBox.shrink()),
                StreamBuilder<User?>(
                  stream: FirebaseAuth.instance.authStateChanges(),
                  builder: (context, snap) {
                    final uid = snap.data?.uid.trim() ?? '';
                    if (uid.isEmpty) return const SizedBox.shrink();
                    return IncomingCallOverlay(myUid: uid);
                  },
                ),
              ],
            ),
          ),
        );
      },
      theme: baseTheme.copyWith(
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          elevation: 0,
          scrolledUnderElevation: 0,
          backgroundColor: AppPalette.card,
          foregroundColor: AppPalette.textPrimary,
          surfaceTintColor: Colors.transparent,
          systemOverlayStyle: AppPalette.overlayLight,
          titleTextStyle: TextStyle(
            fontFamily: fontFamily,
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppPalette.textPrimary,
          ),
        ),
        // Icon buttons keep a 48x48 touch area even though the app shrinks
        // other tap targets to their visible size.
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: AppPalette.card,
          surfaceTintColor: Colors.transparent,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppPalette.border),
          ),
        ),
        dividerTheme: const DividerThemeData(
          color: AppPalette.divider,
          thickness: 1,
          space: 1,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            elevation: 0,
            backgroundColor: AppPalette.blue,
            foregroundColor: Colors.white,
            minimumSize: const Size(64, 48),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: const TextStyle(
              fontFamily: fontFamily,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            elevation: 0,
            foregroundColor: AppPalette.blue,
            side: const BorderSide(color: AppPalette.border),
            backgroundColor: Colors.transparent,
            minimumSize: const Size(64, 48),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: const TextStyle(
              fontFamily: fontFamily,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            elevation: 0,
            backgroundColor: AppPalette.blue,
            foregroundColor: Colors.white,
            disabledBackgroundColor: AppPalette.border,
            disabledForegroundColor: AppPalette.textMuted,
            minimumSize: const Size(64, 48),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: const TextStyle(
              fontFamily: fontFamily,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppPalette.blue,
            minimumSize: const Size(48, 44),
            textStyle: const TextStyle(
              fontFamily: fontFamily,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppPalette.feedBg,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 13,
          ),
          labelStyle: const TextStyle(
            color: AppPalette.textSecondary,
            fontWeight: FontWeight.w600,
          ),
          hintStyle: const TextStyle(
            color: AppPalette.textMuted,
            fontWeight: FontWeight.w500,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: AppPalette.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: AppPalette.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(
              color: AppPalette.blue,
              width: 1.4,
            ),
          ),
        ),
        listTileTheme: const ListTileThemeData(
          dense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          iconColor: AppPalette.textSecondary,
          titleTextStyle: TextStyle(
            fontFamily: fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppPalette.textPrimary,
          ),
          subtitleTextStyle: TextStyle(
            fontFamily: fontFamily,
            fontSize: 13,
            height: 1.35,
            color: AppPalette.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith((states) => Colors.white),
          trackColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return AppPalette.blue;
            }
            return const Color(0xFFEBE5DD);
          }),
        ),
        dropdownMenuTheme: const DropdownMenuThemeData(),
      ),
      navigatorObservers: <NavigatorObserver>[FriendifyRouteObserver()],
      home: const BootGate(),
    );
  }
}

class FriendifyRouteObserver extends NavigatorObserver {
  String _routeLabel(Route<dynamic>? route) {
    final name = route?.settings.name?.trim();
    if (name != null && name.isNotEmpty) return name;
    return route?.runtimeType.toString() ?? 'unknown';
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    AppLog.trace(
      'route.push',
      area: 'navigation',
      fields: <String, Object?>{
        'route': _routeLabel(route),
        'previousRoute': _routeLabel(previousRoute),
      },
    );
    CallManager.instance.onRouteChanged(opened: route);
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    AppLog.trace(
      'route.pop',
      area: 'navigation',
      fields: <String, Object?>{
        'route': _routeLabel(route),
        'previousRoute': _routeLabel(previousRoute),
      },
    );
    CallManager.instance.onRouteChanged(closed: route);
    super.didPop(route, previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    CallManager.instance.onRouteChanged(closed: route);
    super.didRemove(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    AppLog.trace(
      'route.replace',
      area: 'navigation',
      fields: <String, Object?>{
        'route': _routeLabel(newRoute),
        'previousRoute': _routeLabel(oldRoute),
      },
    );
    CallManager.instance.onRouteChanged(opened: newRoute, closed: oldRoute);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}

class BootGate extends StatefulWidget {
  const BootGate({super.key});

  @override
  State<BootGate> createState() => _BootGateState();
}

class _BootGateState extends State<BootGate> {
  bool _loading = true;
  bool _onboardingDone = false;
  bool _onboardingDismissedThisLaunch = false;
  bool _openingOnboarding = false;
  bool _onboardingLaunchQueued = false;

  @override
  void initState() {
    super.initState();
    _loadBootState();
  }

  Future<void> _loadBootState() async {
    try {
      final done = await OnboardingScreen.isDone();
      if (!mounted) return;

      setState(() {
        _onboardingDone = done;
        _loading = false;
      });

      AppLog.trace('boot.onboarding_state_loaded',
          area: 'boot', fields: <String, Object?>{'onboardingDone': done});
      if (!done) {
        _queueOnboardingLaunch();
      }
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _onboardingDone = true;
        _loading = false;
      });
    }
  }

  void _queueOnboardingLaunch() {
    if (!mounted) return;
    if (_loading ||
        _onboardingDone ||
        _onboardingDismissedThisLaunch ||
        _openingOnboarding ||
        _onboardingLaunchQueued) {
      return;
    }

    _onboardingLaunchQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _onboardingLaunchQueued = false;
      if (!mounted || _loading || _onboardingDone || _openingOnboarding) {
        return;
      }
      await _openOnboarding();
    });
  }

  Future<void> _openOnboarding() async {
    if (_openingOnboarding) return;
    _openingOnboarding = true;
    FocusManager.instance.primaryFocus?.unfocus();

    final finished = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => const OnboardingScreen(),
      ),
    );

    if (!mounted) return;

    setState(() {
      _onboardingDone = finished == true;
      _onboardingDismissedThisLaunch = finished != true;
    });

    _openingOnboarding = false;
    if (!_onboardingDone && !_onboardingDismissedThisLaunch) {
      _queueOnboardingLaunch();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const _FullScreenLoader();
    }

    if (!_onboardingDone && !_onboardingDismissedThisLaunch) {
      return const _FullScreenLoader();
    }

    return const AuthGate();
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (_, snap) {
        if (snap.hasError) {
          AppLog.trace('auth.state_error',
              area: 'auth',
              fields: <String, Object?>{'error': snap.error?.runtimeType});
          return const _AuthErrorView();
        }

        if (snap.connectionState == ConnectionState.waiting) {
          return const _FullScreenLoader();
        }

        final user = snap.data;
        AppLog.trace('auth.state_resolved',
            area: 'auth',
            fields: <String, Object?>{
              'signedIn': user != null,
              'uid': user?.uid
            });
        if (user == null) {
          return const AuthScreen();
        }

        return const _SignedInGate();
      },
    );
  }
}

class _SignedInGate extends StatefulWidget {
  const _SignedInGate();

  @override
  State<_SignedInGate> createState() => _SignedInGateState();
}

class _SignedInGateState extends State<_SignedInGate> {
  /// Null while loading; true right after sign up until Quick setup is done.
  bool? _setupPending;
  bool _repairAttempted = false;
  bool _repairingProfile = false;
  Object? _repairError;

  void _queueProfileRepair() {
    if (_repairAttempted || _repairingProfile) return;
    _repairAttempted = true;
    Future<void>.microtask(_repairProfile);
  }

  Future<void> _repairProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    if (mounted) {
      setState(() {
        _repairAttempted = true;
        _repairingProfile = true;
        _repairError = null;
      });
    } else {
      _repairAttempted = true;
      _repairingProfile = true;
      _repairError = null;
    }

    try {
      // A missing profile can mean the account was just deleted: never
      // re-create it for a login that no longer exists.
      if (await _checkAccountStillExists()) return;
      await UserRepository.instance.ensureProfile(
        email: user.email?.trim() ?? '',
        displayName: user.displayName?.trim(),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _repairError = error);
    } finally {
      if (mounted) {
        setState(() => _repairingProfile = false);
      } else {
        _repairingProfile = false;
      }
    }
  }

  static bool _isFreshAccount(User? user) {
    final created = user?.metadata.creationTime;
    final lastSignIn = user?.metadata.lastSignInTime;
    if (created == null || lastSignIn == null) return false;
    return lastSignIn.difference(created).inSeconds.abs() < 30 &&
        DateTime.now().difference(created).inMinutes < 10;
  }

  /// Asks the server whether this account still exists. If it was deleted
  /// or turned off, sign out instead of showing the saved copy. Offline or
  /// any other error: stay signed in.
  /// Returns true when it signed the person out.
  Future<bool> _checkAccountStillExists() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    try {
      await user.reload();
    } on FirebaseAuthException catch (e) {
      final String? notice = switch (e.code) {
        'user-not-found' => 'This account was deleted.',
        'user-disabled' =>
          'This account is turned off. Contact support for help.',
        'user-token-expired' ||
        'invalid-user-token' =>
          'Your sign-in expired. Please log in again.',
        _ => null,
      };
      if (notice == null) return false;
      AppLog.trace('auth.account_gone',
          area: 'auth', fields: <String, Object?>{'code': e.code});
      AuthScreen.showNoticeOnNextOpen(notice);
      await safeSignOut(allowDuringCall: true);
      return true;
    } catch (_) {
      // Offline or unknown: keep the session.
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _checkAccountStillExists();
    QuickSetupScreen.isPending().then((pending) async {
      // A brand-new account (any sign-in method) also gets Quick setup.
      final fresh = _isFreshAccount(FirebaseAuth.instance.currentUser);
      if (fresh && !pending) await QuickSetupScreen.markPending();
      if (mounted) setState(() => _setupPending = pending || fresh);
    }).catchError((_) {
      if (mounted) setState(() => _setupPending = false);
    });
  }

  bool _fullScreenAsked = false;

  /// Once per app run, a little after the home screen shows.
  void _askFullScreenCallsOnce() {
    if (_fullScreenAsked) return;
    _fullScreenAsked = true;
    Future<void>.delayed(const Duration(seconds: 2), () {
      final ctx = rootNavigatorKey.currentContext;
      if (ctx != null && ctx.mounted) maybeAskFullScreenCalls(ctx);
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppUserModel?>(
      stream: UserRepository.instance.watchMe(),
      builder: (_, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const _FullScreenLoader();
        }

        final me = snap.data;
        if (me != null && me.isAdminBlocked) {
          return _BlockedAccountView(reason: me.adminBlockReason);
        }

        if (me == null) {
          if (_repairError != null ||
              (_repairAttempted && !_repairingProfile)) {
            return _ProfileRecoveryView(
              onRetry: _repairingProfile ? null : _repairProfile,
              onSignOut: _signOutAfterProfileFailure,
            );
          }

          _queueProfileRepair();
          return const _FullScreenLoader();
        }

        if (_setupPending == null) {
          return const _FullScreenLoader();
        }
        if (_setupPending == true) {
          return QuickSetupScreen(
            me: me,
            onDone: () => setState(() => _setupPending = false),
          );
        }

        // 18+ only: every account needs a date of birth, on every device.
        if (!hasStoredBirthDate(me)) return AgeGateScreen(me: me);
        if (isStoredUnderAge(me)) return const UnderAgeScreen();

        _askFullScreenCallsOnce();
        return const MainShellScreen();
      },
    );
  }

  Future<void> _signOutAfterProfileFailure() async {
    try {
      AuthScreen.clearNextFormOnOpen();
      await FirebaseAuth.instance.signOut();
    } catch (_) {
      // The auth stream will keep the recovery screen visible if sign out fails.
    }
  }
}

class _ProfileRecoveryView extends StatelessWidget {
  const _ProfileRecoveryView({
    required this.onRetry,
    required this.onSignOut,
  });

  final VoidCallback? onRetry;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppPalette.pageBg,
      body: DecoratedBox(
        decoration: const BoxDecoration(color: AppPalette.pageBg),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: AppPalette.blue.withValues(
                              alpha: 0.12,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.person_search_rounded,
                            color: AppPalette.blue,
                            size: 32,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Profile setup needs attention',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppPalette.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'We could not finish loading your Friendify profile. Retry setup, or sign out and sign in again.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppPalette.textSecondary,
                            fontWeight: FontWeight.w700,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: onRetry,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Retry setup'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: onSignOut,
                            icon: const Icon(Icons.logout_rounded),
                            label: const Text('Sign out'),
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

class _BlockedAccountView extends StatelessWidget {
  const _BlockedAccountView({required this.reason});

  final String reason;

  Future<void> _signOut() async {
    try {
      AuthScreen.clearNextFormOnOpen();
      await FirebaseAuth.instance.signOut();
    } catch (_) {
      // The auth stream will keep this screen visible if sign out fails.
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeReason = reason.trim();

    return Scaffold(
      backgroundColor: AppPalette.pageBg,
      body: DecoratedBox(
        decoration: const BoxDecoration(color: AppPalette.pageBg),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626).withValues(
                              alpha: 0.12,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.block_rounded,
                            color: Color(0xFFDC2626),
                            size: 32,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Account restricted',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppPalette.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          safeReason.isEmpty
                              ? 'Your account is currently restricted by the Friendify team. Please contact support if you think this is a mistake.'
                              : 'Your account is currently restricted. Reason: $safeReason',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppPalette.textSecondary,
                            fontWeight: FontWeight.w700,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _signOut,
                            icon: const Icon(Icons.logout_rounded),
                            label: const Text('Sign out'),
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

/// One calm loading screen for every start-up step, so the text never
/// changes while the app gets ready.
class _FullScreenLoader extends StatelessWidget {
  const _FullScreenLoader();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppPalette.pageBg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FriendifyMark(size: 96, semanticLabel: 'Friendify'),
                SizedBox(height: 18),
                Text(
                  'Friendify',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    color: AppPalette.textPrimary,
                    letterSpacing: -0.4,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Someone to talk to, whenever you need it.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppPalette.textSecondary,
                    height: 1.4,
                  ),
                ),
                SizedBox(height: 28),
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: AppPalette.blue,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthErrorView extends StatelessWidget {
  const _AuthErrorView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 54),
                    const SizedBox(height: 12),
                    const Text(
                      'Could not load your session',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Please sign in again.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () async {
                        try {
                          AuthScreen.clearNextFormOnOpen();
                          await FirebaseAuth.instance.signOut();
                        } catch (_) {
                          // ignore sign out failure
                        }
                      },
                      child: const Text('Go to Login'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
