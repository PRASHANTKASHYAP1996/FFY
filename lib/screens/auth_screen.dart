import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/constants/legal_links.dart';
import '../core/theme/app_palette.dart';
import '../repositories/user_repository.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_type.dart';
import '../widgets/friendify_mark.dart';
import '../widgets/ui/app_ui.dart';
import 'crisis_help_screen.dart';
import 'legal_policy_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  static bool _clearFormOnNextBuild = false;

  static void clearNextFormOnOpen() {
    _clearFormOnNextBuild = true;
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
  String? error;

  /// Neutral confirmation shown after a password reset was requested.
  String? info;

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
    error = null;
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

    if (!_isValidEmail(email)) {
      setState(() => error = 'Please enter a valid email address.');
      return;
    }

    if (pass.length < 6) {
      setState(() => error = 'Password must be at least 6 characters.');
      return;
    }

    if (!isLogin && name.isEmpty) {
      setState(() => error = 'Please enter your name.');
      return;
    }

    if (!isLogin && name.length > 40) {
      setState(() => error = 'Name must be 40 characters or less.');
      return;
    }

    setState(() {
      loading = true;
      error = null;
      info = null;
    });

    try {
      if (isLogin) {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: pass,
        );
        await _userRepository.ensureProfile(email: email);
      } else {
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
      if (!mounted) return;
      setState(() => error = _friendlyAuthError(e));
    }

    if (!mounted) return;
    setState(() => loading = false);
  }

  /// Sends a password reset email to the address typed in the email field.
  /// The confirmation is the same whether or not an account exists, so the
  /// screen never reveals which emails are registered.
  Future<void> _forgotPassword() async {
    if (loading) return;

    final email = _email.text.trim();
    if (!_isValidEmail(email)) {
      setState(() {
        info = null;
        error = 'Enter your email address above, then tap Forgot password.';
      });
      return;
    }

    _dismissAnyFocus();
    setState(() {
      loading = true;
      error = null;
      info = null;
    });

    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      if (e.code != 'user-not-found') {
        if (!mounted) return;
        setState(() {
          loading = false;
          error = _friendlyAuthError(e);
        });
        return;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = _friendlyAuthError(e);
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      loading = false;
      info = 'If an account exists for $email, we have sent a link to reset '
          'your password. Check your inbox and spam folder.';
    });
  }

  void _toggleMode() {
    if (loading) return;

    _dismissAnyFocus();
    setState(() {
      isLogin = !isLogin;
      error = null;
      info = null;
    });
    _dismissAnyFocusAfterBuild();
  }

  void _openPolicy(LegalPolicyKind kind) {
    _dismissAnyFocus();
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LegalPolicyScreen(kind: kind)),
    );
  }

  void _showInfoSheet({
    required String title,
    required String body,
  }) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppPalette.card,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              MediaQuery.of(sheetContext).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppPalette.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    body,
                    style: const TextStyle(
                      color: AppPalette.textSecondary,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: const Text('Close'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------- brand

  Widget _brandLockup() {
    return const Column(
      children: [
        FriendifyMark(size: 84, semanticLabel: 'Friendify'),
        SizedBox(height: 14),
        Text('Friendify', style: AppType.display),
        SizedBox(height: 6),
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
  }) {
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
      floatingLabelStyle: const TextStyle(
        fontWeight: FontWeight.w500,
        color: AppPalette.blue,
      ),
      hintStyle: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        color: AppPalette.textMuted,
      ),
      border: border(AppPalette.border),
      enabledBorder: border(AppPalette.border),
      focusedBorder: border(AppPalette.blue, 1.5),
    );
  }

  Widget _infoBanner(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppPalette.blueTint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.mark_email_read_outlined,
              size: 18,
              color: AppPalette.blue,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 14,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: AppPalette.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorBanner(String message) {
    const red = Color(0xFFD92D20);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFECDCA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline_rounded, size: 18, color: red),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 14,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: red,
              ),
            ),
          ),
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
      padding: const EdgeInsets.all(20),
      child: FocusScope(
        key: ValueKey('auth_form_scope_$isLogin'),
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _modeSwitch(),
              const SizedBox(height: 22),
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
              const SizedBox(height: 20),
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
                  autofillHints: const [AutofillHints.name],
                  onTapOutside: (_) => _dismissAnyFocus(),
                  decoration: _fieldDecoration(
                    label: 'Name',
                    hint: 'Your full name',
                    icon: Icons.person_outline_rounded,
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
                onTapOutside: (_) => _dismissAnyFocus(),
                decoration: _fieldDecoration(
                  label: 'Email',
                  hint: 'you@example.com',
                  icon: Icons.mail_outline_rounded,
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
                onTapOutside: (_) => _dismissAnyFocus(),
                decoration: _fieldDecoration(
                  label: 'Password',
                  hint: 'At least 6 characters',
                  icon: Icons.lock_outline_rounded,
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
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: const Text('Forgot password?'),
                  ),
                ),
              if (info != null) ...[
                const SizedBox(height: 8),
                _infoBanner(info!),
              ],
              if (error != null) ...[
                SizedBox(height: isLogin ? 8 : 14),
                _errorBanner(error!),
              ],
              SizedBox(height: isLogin ? 12 : 20),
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

  Widget _trustStrip() {
    return const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _TrustItem(
            icon: Icons.lock_outline_rounded,
            label: 'Private\nvoice calls',
          ),
        ),
        Expanded(
          child: _TrustItem(
            icon: Icons.people_outline_rounded,
            label: 'Real people,\nreal listening',
          ),
        ),
        Expanded(
          child: _TrustItem(
            icon: Icons.verified_user_outlined,
            label: 'Secure\naccount',
          ),
        ),
      ],
    );
  }

  Widget _crisisHelpTile() {
    const amber = Color(0xFFB54708);
    return Material(
      color: const Color(0xFFFFFAEB),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFFEDF89)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const CrisisHelpScreen()),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: Color(0xFFFEF0C7),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.health_and_safety_outlined,
                  size: 19,
                  color: amber,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Crisis help',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.textPrimary,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Immediate support if you feel unsafe.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: FontWeight.w400,
                        color: AppPalette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: amber, size: 22),
            ],
          ),
        ),
      ),
    );
  }

  Widget _launchLinkTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 20, color: AppPalette.textSecondary),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: AppPalette.textPrimary,
        ),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: AppPalette.textMuted,
      ),
      onTap: onTap,
    );
  }

  /// Debug-only shortcut to the in-app policy copy.
  Widget _launchInfoCard() {
    return Container(
      decoration: AppPalette.cardDecoration(radius: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        children: [
          _launchLinkTile(
            icon: Icons.privacy_tip_outlined,
            title: 'Privacy Policy',
            onTap: () => _showInfoSheet(
              title: 'Privacy Policy',
              body: LegalLinks.privacyPolicyMessage,
            ),
          ),
          const Divider(height: 1, color: AppPalette.divider),
          _launchLinkTile(
            icon: Icons.description_outlined,
            title: 'Terms of Service',
            onTap: () => _showInfoSheet(
              title: 'Terms of Service',
              body: LegalLinks.termsOfServiceMessage,
            ),
          ),
          const Divider(height: 1, color: AppPalette.divider),
          _launchLinkTile(
            icon: Icons.receipt_long_outlined,
            title: 'Refund / Cancellation Policy',
            onTap: () => _showInfoSheet(
              title: 'Refund / Cancellation Policy',
              body: LegalLinks.refundCancellationPolicyMessage,
            ),
          ),
          const Divider(height: 1, color: AppPalette.divider),
          _launchLinkTile(
            icon: Icons.support_agent_rounded,
            title: 'Support',
            onTap: () => _showInfoSheet(
              title: 'Support',
              body: LegalLinks.supportMessage,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _screenFocusNode,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
        ),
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
              SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.gutter,
                        36,
                        AppSpace.gutter,
                        AppSpace.xxl,
                      ),
                      children: [
                        _brandLockup(),
                        const SizedBox(height: 28),
                        _formCard(),
                        const SizedBox(height: 22),
                        _trustStrip(),
                        const SizedBox(height: 22),
                        _crisisHelpTile(),
                        if (kDebugMode) ...[
                          const SizedBox(height: 12),
                          _launchInfoCard(),
                        ],
                        const SizedBox(height: 22),
                        const Text(
                          'Friendify — by PowerX',
                          textAlign: TextAlign.center,
                          style: AppType.caption,
                        ),
                      ],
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

class _TrustItem extends StatelessWidget {
  final IconData icon;
  final String label;

  const _TrustItem({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(
            color: AppPalette.blueTint,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 19, color: AppPalette.blue),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 12,
            height: 1.35,
            fontWeight: FontWeight.w500,
            color: AppPalette.textSecondary,
          ),
        ),
      ],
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
            padding: const EdgeInsets.symmetric(vertical: 11),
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
