import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_palette.dart';
import '../repositories/user_repository.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_type.dart';
import '../widgets/friendify_mark.dart';
import '../widgets/ui/app_ui.dart';
import 'crisis_help_screen.dart';
import 'legal_policy_screen.dart';
import 'quick_setup_screen.dart';
import '../services/google_auth_service.dart';
import '../widgets/google_g_mark.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  static bool _clearFormOnNextBuild = false;

  static void clearNextFormOnOpen() {
    _clearFormOnNextBuild = true;
  }

  static bool _openInSignUp = false;

  static String? _noticeOnNextOpen;

  /// A message to show in the top popup the next time this screen opens,
  /// e.g. after the app signs out an account that no longer exists.
  static void showNoticeOnNextOpen(String message) {
    _noticeOnNextOpen = message;
  }

  /// Welcome screen choice: open on Sign up or on Log in.
  static void openNextIn({required bool signUp}) {
    _openInSignUp = signUp;
  }

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final UserRepository _userRepository = UserRepository.instance;

  final TextEditingController _email = TextEditingController();
  final TextEditingController _pass = TextEditingController();
  final TextEditingController _name = TextEditingController();
  final FocusNode _screenFocusNode = FocusNode(
    debugLabel: 'auth_screen_root',
    skipTraversal: true,
    canRequestFocus: false,
  );
  final FocusNode _signUpNameFocusNode = FocusNode(debugLabel: 'signup_name');
  final FocusNode _loginEmailFocusNode = FocusNode(debugLabel: 'login_email');
  final FocusNode _loginPasswordFocusNode = FocusNode(
    debugLabel: 'login_password',
  );
  final FocusNode _signUpEmailFocusNode = FocusNode(
    debugLabel: 'signup_email',
  );
  final FocusNode _signUpPasswordFocusNode = FocusNode(
    debugLabel: 'signup_password',
  );

  late final TapGestureRecognizer _termsTap = TapGestureRecognizer()
    ..onTap = () => _openPolicy(LegalPolicyKind.terms);
  late final TapGestureRecognizer _privacyTap = TapGestureRecognizer()
    ..onTap = () => _openPolicy(LegalPolicyKind.privacy);

  bool isLogin = true;
  bool loading = false;
  bool _obscurePassword = true;

  /// Short phone: drop secondary text so the screen fits without scrolling.
  bool _compact = false;

  /// Error popup at the top of the screen. It fades out on its own, so the
  /// form (and its button) never moves.
  String _toastText = '';
  bool _toastVisible = false;
  Timer? _toastTimer;

  /// Which field the last error was about: 'name', 'email' or 'password'.
  String? _badField;

  FocusNode get _activeEmailFocusNode =>
      isLogin ? _loginEmailFocusNode : _signUpEmailFocusNode;

  FocusNode get _activePasswordFocusNode =>
      isLogin ? _loginPasswordFocusNode : _signUpPasswordFocusNode;

  @override
  void initState() {
    super.initState();
    if (AuthScreen._clearFormOnNextBuild) {
      AuthScreen._clearFormOnNextBuild = false;
      _clearFormAfterSignOut();
    }
    if (AuthScreen._openInSignUp) {
      AuthScreen._openInSignUp = false;
      isLogin = false;
    }
    final notice = AuthScreen._noticeOnNextOpen;
    if (notice != null) {
      AuthScreen._noticeOnNextOpen = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showError(notice);
      });
    }
    _dismissAnyFocusAfterBuild();
  }

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    _name.dispose();
    _screenFocusNode.dispose();
    _signUpNameFocusNode.dispose();
    _loginEmailFocusNode.dispose();
    _loginPasswordFocusNode.dispose();
    _signUpEmailFocusNode.dispose();
    _signUpPasswordFocusNode.dispose();
    _termsTap.dispose();
    _privacyTap.dispose();
    _toastTimer?.cancel();
    super.dispose();
  }

  void _dismissAnyFocus() {
    for (final node in <FocusNode>[
      _signUpNameFocusNode,
      _loginEmailFocusNode,
      _loginPasswordFocusNode,
      _signUpEmailFocusNode,
      _signUpPasswordFocusNode,
    ]) {
      node.unfocus(disposition: UnfocusDisposition.scope);
    }
    FocusManager.instance.primaryFocus?.unfocus(
      disposition: UnfocusDisposition.scope,
    );
  }

  void _dismissAnyFocusAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _dismissAnyFocus();
    });
  }

  void _clearFormAfterSignOut() {
    _email.clear();
    _pass.clear();
    _name.clear();
    isLogin = true;
    loading = false;
    _obscurePassword = true;
    _toastVisible = false;
    _badField = null;
    debugPrint('auth.form_cleared_after_signout');
  }

  String _friendlyAuthError(Object e) {
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-email':
          return 'Please enter a valid email address.';
        case 'user-disabled':
          return 'This account has been disabled.';
        case 'user-not-found':
          return 'No account found with this email.';
        case 'wrong-password':
        case 'invalid-credential':
          return 'Incorrect email or password.';
        case 'email-already-in-use':
          return 'This email is already registered.';
        case 'weak-password':
          return 'Password is too weak. Use at least 6 characters.';
        case 'too-many-requests':
          return 'Too many attempts. Please try again later.';
        case 'network-request-failed':
          return 'Network error. Check your internet connection.';
        default:
          return e.message?.trim().isNotEmpty == true
              ? e.message!.trim()
              : 'Authentication failed. Please try again.';
      }
    }

    final text = e.toString().trim();
    if (text.startsWith('Exception:')) {
      return text.replaceFirst('Exception:', '').trim();
    }
    return 'Something went wrong. Please try again.';
  }

  void _showError(String message, {String? field}) {
    _toastTimer?.cancel();
    setState(() {
      _toastText = message;
      _toastVisible = true;
      _badField = field;
    });
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _toastVisible = false);
    });
  }

  void _clearFieldError(String field) {
    if (_badField == field) setState(() => _badField = null);
  }

  String? _fieldForAuthError(Object e) {
    if (e is! FirebaseAuthException) return null;
    switch (e.code) {
      case 'invalid-email':
      case 'user-not-found':
      case 'email-already-in-use':
        return 'email';
      case 'wrong-password':
      case 'weak-password':
        return 'password';
    }
    return null;
  }

  bool _isValidEmail(String value) {
    final email = value.trim();
    if (email.isEmpty) return false;
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);
  }

  Future<void> submit() async {
    if (loading) return;

    final email = _email.text.trim();
    final pass = _pass.text.trim();
    final name = _name.text.trim();

    if (!isLogin && name.isEmpty) {
      _showError('Please enter your name.', field: 'name');
      return;
    }

    if (!isLogin && name.length > 40) {
      _showError('Name must be 40 characters or less.', field: 'name');
      return;
    }

    if (!_isValidEmail(email)) {
      _showError('Please enter a valid email address.', field: 'email');
      return;
    }

    if (pass.length < 6) {
      _showError('Password must be at least 6 characters.', field: 'password');
      return;
    }

    _toastTimer?.cancel();
    setState(() {
      loading = true;
      _toastVisible = false;
      _badField = null;
    });

    try {
      if (isLogin) {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: pass,
        );
        await _userRepository.ensureProfile(email: email);
      } else {
        // Ask topics and languages once the account exists.
        await QuickSetupScreen.markPending();
        await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email,
          password: pass,
        );
        await _userRepository.ensureProfile(
          email: email,
          displayName: name,
        );
      }
    } catch (e) {
      if (!isLogin && FirebaseAuth.instance.currentUser == null) {
        await QuickSetupScreen.clearPending();
      }
      if (!mounted) return;
      setState(() => loading = false);
      _showError(_friendlyAuthError(e), field: _fieldForAuthError(e));
      return;
    }

    if (!mounted) return;
    setState(() => loading = false);
  }

  /// Opens the reset panel. The confirmation is the same whether or not an
  /// account exists, so the app never reveals which emails are registered.
  Future<void> _forgotPassword() async {
    if (loading) return;
    _dismissAnyFocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppPalette.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ResetPasswordSheet(
        initialEmail: _email.text.trim(),
        isValidEmail: _isValidEmail,
        friendlyError: _friendlyAuthError,
      ),
    );
  }

  void _toggleMode() {
    if (loading) return;

    _dismissAnyFocus();
    setState(() {
      isLogin = !isLogin;
      _toastVisible = false;
      _badField = null;
    });
    _dismissAnyFocusAfterBuild();
  }

  void _openPolicy(LegalPolicyKind kind) {
    _dismissAnyFocus();
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LegalPolicyScreen(kind: kind)),
    );
  }

  // ---------------------------------------------------------------- brand

  /// [compact] is for short phones, so the whole screen fits without
  /// scrolling.
  Widget _brandLockup({required bool compact}) {
    if (compact) {
      return const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FriendifyMark(size: 36, semanticLabel: 'Friendify'),
          SizedBox(width: 10),
          Text('Friendify', style: AppType.h1),
        ],
      );
    }
    return const Column(
      children: [
        FriendifyMark(size: 64, semanticLabel: 'Friendify'),
        SizedBox(height: 10),
        Text('Friendify', style: AppType.h1),
        SizedBox(height: 4),
        Text(
          'Someone to talk to, whenever you need it.',
          textAlign: TextAlign.center,
          style: AppType.body,
        ),
      ],
    );
  }

  // ----------------------------------------------------------------- form

  Widget _modeSwitch() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppPalette.feedBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ModeButton(
              tapTargetKey: const ValueKey('auth_mode_login_button'),
              text: 'Log in',
              selected: isLogin,
              onTap: loading
                  ? null
                  : () {
                      if (!isLogin) _toggleMode();
                    },
            ),
          ),
          Expanded(
            child: _ModeButton(
              tapTargetKey: const ValueKey('auth_mode_signup_button'),
              text: 'Sign up',
              selected: !isLogin,
              onTap: loading
                  ? null
                  : () {
                      if (isLogin) _toggleMode();
                    },
            ),
          ),
        ],
      ),
    );
  }

  static const TextStyle _fieldTextStyle = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w500,
    color: AppPalette.textPrimary,
  );

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    required IconData icon,
    Widget? suffix,
    bool hasError = false,
    String? helper,
  }) {
    const red = Color(0xFFD92D20);
    OutlineInputBorder border(Color color, [double width = 1]) {
      return OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
    }

    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: AppPalette.pageBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      prefixIcon: Icon(icon, size: 20, color: AppPalette.textMuted),
      prefixIconConstraints: const BoxConstraints(minWidth: 46),
      suffixIcon: suffix,
      labelStyle: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        color: AppPalette.textSecondary,
      ),
      floatingLabelStyle: TextStyle(
        fontWeight: FontWeight.w500,
        color: hasError ? red : AppPalette.blue,
      ),
      helperText: helper,
      helperStyle: const TextStyle(
        fontSize: 12,
        color: AppPalette.textSecondary,
      ),
      hintStyle: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        color: AppPalette.textMuted,
      ),
      border: border(AppPalette.border),
      enabledBorder: hasError ? border(red, 1.5) : border(AppPalette.border),
      focusedBorder: border(hasError ? red : AppPalette.blue, 1.5),
    );
  }

  Future<void> _googleSignIn() async {
    if (loading) return;
    _dismissAnyFocus();
    setState(() {
      loading = true;
      _toastVisible = false;
      _badField = null;
    });
    try {
      await GoogleAuthService.signIn();
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        _showError(_friendlyAuthError(e));
      }
      return;
    }
    if (mounted) setState(() => loading = false);
  }

  Widget _googleButton() {
    return SizedBox(
      width: double.infinity,
      height: _compact ? 46 : 50,
      child: OutlinedButton(
        key: const ValueKey('auth_google_button'),
        onPressed: loading ? null : _googleSignIn,
        style: OutlinedButton.styleFrom(
          backgroundColor: AppPalette.card,
          foregroundColor: AppPalette.textPrimary,
          side: const BorderSide(color: AppPalette.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GoogleGMark(size: 20),
            SizedBox(width: 12),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Continue with Google',
                  maxLines: 1,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _orDivider() {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: _compact ? 8 : 12),
      child: const Row(
        children: [
          Expanded(child: Divider(color: AppPalette.divider)),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: Text('or with email', style: AppType.caption),
          ),
          Expanded(child: Divider(color: AppPalette.divider)),
        ],
      ),
    );
  }

  Widget _submitButton() {
    return AppPrimaryButton(
      label: isLogin ? 'Log in' : 'Create account',
      loading: loading,
      onPressed: submit,
    );
  }

  Widget _consentLine() {
    const base = TextStyle(
      fontSize: 13,
      height: 1.45,
      fontWeight: FontWeight.w400,
      color: AppPalette.textSecondary,
    );
    const link = TextStyle(
      fontWeight: FontWeight.w600,
      color: AppPalette.blue,
    );
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          const TextSpan(text: 'By creating an account you agree to our '),
          TextSpan(text: 'Terms', style: link, recognizer: _termsTap),
          const TextSpan(text: ' and '),
          TextSpan(
              text: 'Privacy Policy', style: link, recognizer: _privacyTap),
          const TextSpan(text: '.'),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }

  Widget _formCard() {
    return Container(
      key: ValueKey('auth_form_card_$isLogin'),
      decoration: AppPalette.elevatedCardDecoration(radius: 24),
      padding: EdgeInsets.all(_compact ? 16 : 20),
      child: FocusScope(
        key: ValueKey('auth_form_scope_$isLogin'),
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _modeSwitch(),
              const SizedBox(height: 18),
              Text(
                isLogin ? 'Welcome back' : 'Create your account',
                style: const TextStyle(
                  fontSize: 22,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: AppPalette.textPrimary,
                ),
              ),
              if (!_compact) ...[
                const SizedBox(height: 6),
                Text(
                  isLogin
                      ? 'Log in to pick up where you left off.'
                      : 'It takes less than a minute to get started.',
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    fontWeight: FontWeight.w400,
                    color: AppPalette.textSecondary,
                  ),
                ),
              ],
              SizedBox(height: _compact ? 12 : 16),
              _googleButton(),
              _orDivider(),
              if (!isLogin) ...[
                TextField(
                  key: const ValueKey('auth_name_field'),
                  controller: _name,
                  focusNode: _signUpNameFocusNode,
                  autofocus: false,
                  cursorColor: AppPalette.blue,
                  style: _fieldTextStyle,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _signUpEmailFocusNode.requestFocus(),
                  onChanged: (_) => _clearFieldError('name'),
                  autofillHints: const [AutofillHints.name],
                  onTapOutside: (_) => _dismissAnyFocus(),
                  decoration: _fieldDecoration(
                    label: 'Name',
                    hint: 'Your full name',
                    icon: Icons.person_outline_rounded,
                    hasError: _badField == 'name',
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                key: ValueKey('auth_email_field_$isLogin'),
                controller: _email,
                focusNode: _activeEmailFocusNode,
                autofocus: false,
                cursorColor: AppPalette.blue,
                style: _fieldTextStyle,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                onSubmitted: (_) => _activePasswordFocusNode.requestFocus(),
                onChanged: (_) => _clearFieldError('email'),
                onTapOutside: (_) => _dismissAnyFocus(),
                decoration: _fieldDecoration(
                  label: 'Email',
                  hint: 'you@example.com',
                  icon: Icons.mail_outline_rounded,
                  hasError: _badField == 'email',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: ValueKey('auth_password_field_$isLogin'),
                controller: _pass,
                focusNode: _activePasswordFocusNode,
                autofocus: false,
                cursorColor: AppPalette.blue,
                style: _fieldTextStyle,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                autofillHints: isLogin
                    ? const [AutofillHints.password]
                    : const [AutofillHints.newPassword],
                onSubmitted: (_) => submit(),
                onChanged: (_) => _clearFieldError('password'),
                onTapOutside: (_) => _dismissAnyFocus(),
                decoration: _fieldDecoration(
                  label: 'Password',
                  hint: 'At least 6 characters',
                  icon: Icons.lock_outline_rounded,
                  hasError: _badField == 'password',
                  helper: isLogin ? null : 'At least 6 characters',
                  suffix: IconButton(
                    tooltip:
                        _obscurePassword ? 'Show password' : 'Hide password',
                    onPressed: loading
                        ? null
                        : () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20,
                      color: AppPalette.textMuted,
                    ),
                  ),
                ),
              ),
              if (isLogin)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const ValueKey('auth_forgot_password_button'),
                    onPressed: loading ? null : _forgotPassword,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: const Text('Forgot password?'),
                  ),
                ),
              // The 48-tall Forgot password link takes 8 of the 12 px, so the
              // submit button stays where it was.
              SizedBox(height: isLogin ? 4 : 16),
              _submitButton(),
              if (!isLogin) ...[
                const SizedBox(height: 14),
                _consentLine(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- extras

  /// Crisis help stays one tap away on the sign-in screen.
  Widget _bottomLinks() {
    const amber = Color(0xFFB54708);
    return Column(
      children: [
        TextButton.icon(
          key: const ValueKey('auth_crisis_help_button'),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const CrisisHelpScreen()),
          ),
          style: TextButton.styleFrom(
            foregroundColor: amber,
            minimumSize: const Size(0, 48),
          ),
          icon: const Icon(Icons.health_and_safety_outlined, size: 18),
          label: const Text(
            'Feeling unsafe? Get crisis help',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
        if (!_compact)
          const Text('Friendify by PowerX', style: AppType.caption),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _screenFocusNode,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppPalette.overlayLight,
        child: Scaffold(
          backgroundColor: AppPalette.pageBg,
          body: Stack(
            children: [
              // Soft brand wash behind the lockup; fades into the page.
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: AppBackdrop(),
              ),
              // One fixed screen: brand, form, crisis link. It only scrolls
              // when the keyboard leaves too little room.
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = _compact = constraints.maxHeight < 700;
                    return SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: 460,
                              minHeight: constraints.maxHeight,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpace.gutter,
                                AppSpace.md,
                                AppSpace.gutter,
                                AppSpace.sm,
                              ),
                              child: IntrinsicHeight(
                                child: Column(
                                  children: [
                                    const Spacer(),
                                    _brandLockup(compact: compact),
                                    SizedBox(
                                      height:
                                          compact ? AppSpace.md : AppSpace.xl,
                                    ),
                                    _formCard(),
                                    const Spacer(flex: 2),
                                    _bottomLinks(),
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
              _errorToast(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorToast() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: IgnorePointer(
          ignoring: !_toastVisible,
          child: AnimatedSlide(
            offset: _toastVisible ? Offset.zero : const Offset(0, -0.4),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            child: AnimatedOpacity(
              opacity: _toastVisible ? 1 : 0,
              duration: const Duration(milliseconds: 220),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: GestureDetector(
                      onTap: () => setState(() => _toastVisible = false),
                      child: Container(
                        key: const ValueKey('auth_error_toast'),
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
                            const Icon(
                              Icons.error_rounded,
                              size: 20,
                              color: Color(0xFFEF5350),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _toastText,
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 1.35,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.white,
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
            ),
          ),
        ),
      ),
    );
  }
}

/// "Reset your password" panel: email box, then a "Check your email" step.
class _ResetPasswordSheet extends StatefulWidget {
  const _ResetPasswordSheet({
    required this.initialEmail,
    required this.isValidEmail,
    required this.friendlyError,
  });

  final String initialEmail;
  final bool Function(String) isValidEmail;
  final String Function(Object) friendlyError;

  @override
  State<_ResetPasswordSheet> createState() => _ResetPasswordSheetState();
}

class _ResetPasswordSheetState extends State<_ResetPasswordSheet> {
  late final TextEditingController _email =
      TextEditingController(text: widget.initialEmail);
  bool _sending = false;
  String? _sentTo;
  String? _problem;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _fail(Object e) {
    if (!mounted) return;
    setState(() {
      _sending = false;
      _problem = widget.friendlyError(e);
    });
  }

  Future<void> _send() async {
    if (_sending) return;
    final email = _email.text.trim();
    if (!widget.isValidEmail(email)) {
      setState(() => _problem = 'Please enter a valid email address.');
      return;
    }
    setState(() {
      _sending = true;
      _problem = null;
    });
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      // Same answer whether or not the account exists.
      if (e.code != 'user-not-found') return _fail(e);
    } catch (e) {
      return _fail(e);
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      _sentTo = email;
    });
  }

  OutlineInputBorder _border(Color color, double width) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  @override
  Widget build(BuildContext context) {
    const red = Color(0xFFD92D20);
    const title = TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      color: AppPalette.textPrimary,
    );
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final sentTo = _sentTo;
    final hasProblem = _problem != null;

    final List<Widget> children;
    if (sentTo != null) {
      children = [
        Center(
          child: Container(
            width: 60,
            height: 60,
            decoration: const BoxDecoration(
              color: AppPalette.blueTint,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check_rounded,
                size: 32, color: AppPalette.blue),
          ),
        ),
        const SizedBox(height: 16),
        const Center(child: Text('Check your email', style: title)),
        const SizedBox(height: 8),
        Text(
          'If an account exists for $sentTo, we sent a link to reset your '
          'password. Check your inbox and spam folder.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            height: 1.45,
            color: AppPalette.textSecondary,
          ),
        ),
        const SizedBox(height: 22),
        AppPrimaryButton(
          key: const ValueKey('reset_back_to_login'),
          label: 'Back to log in',
          onPressed: () => Navigator.pop(context),
        ),
      ];
    } else {
      children = [
        const Text('Reset your password', style: title),
        const SizedBox(height: 6),
        Text(
          _problem ?? "We'll email you a link to set a new one.",
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            fontWeight: hasProblem ? FontWeight.w500 : FontWeight.w400,
            color: hasProblem ? red : AppPalette.textSecondary,
          ),
        ),
        const SizedBox(height: 18),
        TextField(
          key: const ValueKey('reset_email_field'),
          controller: _email,
          enabled: !_sending,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.send,
          autofillHints: const [AutofillHints.email],
          onSubmitted: (_) => _send(),
          onChanged: (_) {
            if (hasProblem) setState(() => _problem = null);
          },
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: AppPalette.textPrimary,
          ),
          decoration: InputDecoration(
            hintText: 'you@example.com',
            filled: true,
            fillColor: AppPalette.pageBg,
            prefixIcon: const Icon(Icons.mail_outline_rounded,
                size: 20, color: AppPalette.textMuted),
            enabledBorder:
                hasProblem ? _border(red, 1.5) : _border(AppPalette.border, 1),
            focusedBorder: _border(hasProblem ? red : AppPalette.blue, 1.5),
            disabledBorder: _border(AppPalette.border, 1),
          ),
        ),
        const SizedBox(height: 18),
        AppPrimaryButton(
          key: const ValueKey('reset_send_button'),
          label: 'Send reset link',
          loading: _sending,
          onPressed: _send,
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            onPressed: _sending ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ),
      ];
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 20 + bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  final Key? tapTargetKey;
  final String text;
  final bool selected;
  final VoidCallback? onTap;

  const _ModeButton({
    this.tapTargetKey,
    required this.text,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: selected ? AppPalette.card : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        boxShadow: selected
            ? const [
                BoxShadow(
                  color: Color(0x140F1F3D),
                  blurRadius: 6,
                  offset: Offset(0, 1),
                ),
              ]
            : const [],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            key: tapTargetKey,
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? AppPalette.textPrimary
                      : AppPalette.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
