import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_palette.dart';
import '../repositories/user_repository.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_type.dart';
import '../widgets/friendify_mark.dart';
import '../widgets/ui/app_ui.dart';

class OnboardingScreen extends StatefulWidget {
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

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  final _nameController = TextEditingController();
  final _topicsController = TextEditingController();
  final _languagesController = TextEditingController();
  int _page = 0;
  String _intent = 'talk';
  bool _callEnabled = true;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    _nameController.dispose();
    _topicsController.dispose();
    _languagesController.dispose();
    super.dispose();
  }

  // Tappable presets. Topic wording deliberately contains the Discover mood
  // keywords (lonely, stress, work, breakup, relationship, listen) so a
  // listener who taps these actually shows up when someone picks that mood.
  static const List<String> _suggestedTopics = <String>[
    'Loneliness',
    'Stress & anxiety',
    'Work & career',
    'Breakup',
    'Relationships',
    'Study & exams',
    'Family',
    'Just listening',
  ];

  static const List<String> _suggestedLanguages = <String>[
    'English',
    'Hindi',
    'Tamil',
    'Telugu',
    'Bengali',
    'Marathi',
    'Punjabi',
    'Kannada',
  ];

  List<String> _splitCsv(String value) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in value.split(',')) {
      final item = raw.trim();
      if (item.isEmpty) continue;
      final key = item.toLowerCase();
      if (seen.contains(key)) continue;
      seen.add(key);
      out.add(item);
    }
    return out;
  }

  bool _csvContains(TextEditingController c, String value) => _splitCsv(c.text)
      .any((item) => item.toLowerCase() == value.toLowerCase());

  /// Add the preset if missing, remove it if already there, then rewrite the
  /// field so hand-typed entries are preserved and the caret stays at the end.
  void _toggleCsv(TextEditingController c, String value) {
    if (_saving) return;
    final items = _splitCsv(c.text);
    final idx = items.indexWhere((i) => i.toLowerCase() == value.toLowerCase());
    if (idx >= 0) {
      items.removeAt(idx);
    } else {
      items.add(value);
    }
    final text = items.join(', ');
    c.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {});
  }

  Widget _suggestionChips(TextEditingController c, List<String> options) {
    return Padding(
      padding: EdgeInsets.zero,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: options.map((option) {
          final selected = _csvContains(c, option);
          return InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => _toggleCsv(c, option),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              decoration: BoxDecoration(
                color: selected ? AppPalette.blue : AppPalette.blueTint,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected ? Icons.check_rounded : Icons.add_rounded,
                    size: 14,
                    color: selected ? Colors.white : AppPalette.blue,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      option,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: selected ? Colors.white : AppPalette.blue,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  Future<void> _finish({bool skipProfileSave = false}) async {
    if (_saving) return;

    final currentUser = FirebaseAuth.instance.currentUser;
    final shouldSaveProfile = currentUser != null && !skipProfileSave;
    final name = _nameController.text.trim();
    final topics = _splitCsv(_topicsController.text);
    final languages = _splitCsv(_languagesController.text);

    if (shouldSaveProfile) {
      if (name.isEmpty) {
        _showSnack('Add your display name to continue.');
        if (_page != _formPage) {
          await _controller.animateToPage(
            _formPage,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOut,
          );
        }
        return;
      }
      if (topics.isEmpty || languages.isEmpty) {
        _showSnack('Add at least one topic and one language.');
        if (_page != _formPage) {
          await _controller.animateToPage(
            _formPage,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOut,
          );
        }
        return;
      }
    }

    setState(() => _saving = true);

    try {
      if (shouldSaveProfile) {
        final isListener = _intent == 'listen' || _intent == 'both';
        final existing = await UserRepository.instance.getMe();
        await UserRepository.instance.ensureProfile(
          email: currentUser.email?.trim() ?? '',
          displayName: name,
        );
        await UserRepository.instance.updateProfile(
          displayName: name,
          bio: existing?.bio ?? '',
          gender: existing?.gender ?? '',
          city: existing?.city ?? '',
          state: existing?.state ?? '',
          country: existing?.country ?? '',
          topics: topics,
          languages: languages,
        );
        await UserRepository.instance.setListenerMode(isListener);
        await UserRepository.instance.setOnlyChatMode(!_callEnabled);
        if (isListener) {
          await UserRepository.instance.setListenerRate(5);
        }
      }

      await OnboardingScreen.markDone();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      _showSnack('Could not save onboarding. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _next() {
    if (_page >= 2) {
      _finish();
    } else {
      _controller.nextPage(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }
  }

  void _previous() {
    if (_page <= 0) return;
    _controller.previousPage(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }

  static const int _formPage = 2;

  static const TextStyle _titleStyle = AppType.h1;
  static const TextStyle _bodyStyle = AppType.body;
  static const TextStyle _sectionStyle = AppType.title;
  static const TextStyle _helperStyle = AppType.bodySmall;

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 8, 0),
      child: Row(
        children: [
          const FriendifyMark(size: 30),
          const SizedBox(width: 9),
          const Text(
            'Friendify',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: AppPalette.textPrimary,
              letterSpacing: -0.2,
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: _saving ? null : () => _finish(skipProfileSave: true),
            child: const Text(
              'Skip',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _progressBar() {
    return Semantics(
      label: 'Step ${_page + 1} of 3',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
        child: Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  height: 4,
                  decoration: BoxDecoration(
                    color: i <= _page ? AppPalette.blue : AppPalette.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _brandHero() {
    return const FriendifyMark(size: 112, semanticLabel: 'Friendify');
  }

  Widget _iconHero(IconData icon) {
    return Container(
      width: 104,
      height: 104,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF34A982), AppPalette.blue, AppPalette.blueDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: AppPalette.blue.withValues(alpha: 0.24),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Icon(icon, size: 48, color: Colors.white),
    );
  }

  Widget _featureRow({
    required IconData icon,
    required String title,
    required String subtitle,
    Color bg = AppPalette.blueTint,
    Color fg = AppPalette.blue,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIconTile(icon: icon, background: bg, foreground: fg),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _sectionStyle),
                const SizedBox(height: 2),
                Text(subtitle, style: _helperStyle),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _featureCard(List<Widget> rows) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: AppPalette.elevatedCardDecoration(radius: 20),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              const Divider(
                height: 1,
                thickness: 1,
                indent: 70,
                endIndent: 16,
                color: AppPalette.divider,
              ),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _scrollPage({required List<Widget> children, bool centered = true}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                minHeight: (constraints.maxHeight - 32).clamp(0, 4000),
              ),
              child: Column(
                mainAxisAlignment: centered
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                crossAxisAlignment: centered
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: children,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _welcomePage() {
    return _scrollPage(
      children: [
        _brandHero(),
        const SizedBox(height: 26),
        const Text(
          'Someone to talk to,\nwhenever you need it',
          textAlign: TextAlign.center,
          style: _titleStyle,
        ),
        const SizedBox(height: 10),
        const Text(
          'Friendify connects you with real people for honest, '
          'judgement-free conversations.',
          textAlign: TextAlign.center,
          style: _bodyStyle,
        ),
        const SizedBox(height: 26),
        _featureCard([
          _featureRow(
            icon: Icons.chat_bubble_outline_rounded,
            title: 'Talk',
            subtitle: 'Find a listener for whatever is on your mind.',
          ),
          _featureRow(
            icon: Icons.hearing_rounded,
            title: 'Listen',
            subtitle: 'Be there for someone else when you have time.',
            bg: AppPalette.lavender,
            fg: const Color(0xFF6650B0),
          ),
          _featureRow(
            icon: Icons.translate_rounded,
            title: 'In your language',
            subtitle: 'Match by topic and the languages you speak.',
            bg: AppPalette.sand,
            fg: const Color(0xFF9A6A1F),
          ),
        ]),
      ],
    );
  }

  Widget _trustPage() {
    return _scrollPage(
      children: [
        _iconHero(Icons.verified_user_rounded),
        const SizedBox(height: 26),
        const Text(
          'Clear pricing.\nSafe by design.',
          textAlign: TextAlign.center,
          style: _titleStyle,
        ),
        const SizedBox(height: 10),
        const Text(
          'You stay in control of every conversation.',
          textAlign: TextAlign.center,
          style: _bodyStyle,
        ),
        const SizedBox(height: 26),
        _featureCard([
          _featureRow(
            icon: Icons.forum_outlined,
            title: 'Chat first, call when ready',
            subtitle: 'Start with a message, then request a voice call.',
          ),
          _featureRow(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Rates shown upfront',
            subtitle: 'You see the rate before a paid call starts. Your wallet '
                'tracks credits and activity.',
          ),
          _featureRow(
            icon: Icons.shield_outlined,
            title: 'Report and block',
            subtitle: 'Report or block anyone, at any time.',
            bg: AppPalette.online.withValues(alpha: 0.14),
            fg: const Color(0xFF12956A),
          ),
          _featureRow(
            icon: Icons.support_rounded,
            title: 'Crisis help',
            subtitle:
                'Feeling unsafe or overwhelmed? Open Crisis Help right away.',
            bg: AppPalette.sand,
            fg: const Color(0xFFB45309),
          ),
        ]),
        const SizedBox(height: 16),
        const Text(
          'Policies, support and account deletion are in Profile and Help.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w400,
            color: AppPalette.textMuted,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  Widget _formSection({
    required String title,
    String? helper,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: AppPalette.elevatedCardDecoration(radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: _sectionStyle),
          if (helper != null) ...[
            const SizedBox(height: 3),
            Text(helper, style: _helperStyle),
          ],
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _intentChoice({
    required String value,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final selected = _intent == value;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: _saving ? null : () => setState(() => _intent = value),
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? AppPalette.blueTint : AppPalette.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppPalette.blue : AppPalette.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: selected ? AppPalette.card : AppPalette.feedBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: selected ? AppPalette.blue : AppPalette.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _sectionStyle),
                    const SizedBox(height: 2),
                    Text(subtitle, style: _helperStyle),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: selected ? AppPalette.blue : AppPalette.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _profilePage() {
    return _scrollPage(
      centered: false,
      children: [
        const Text('Set up your profile', style: _titleStyle),
        const SizedBox(height: 6),
        const Text(
          'A few basics so the right people can find you.',
          style: _bodyStyle,
        ),
        const SizedBox(height: 20),
        _formSection(
          title: 'Your name',
          children: [
            TextField(
              controller: _nameController,
              enabled: !_saving,
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.words,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: 'Display name',
                hintText: 'How people should see you',
              ),
            ),
          ],
        ),
        _formSection(
          title: 'What can you talk about?',
          helper: 'Tap all that fit. More topics help more people find you.',
          children: [
            _suggestionChips(_topicsController, _suggestedTopics),
            const SizedBox(height: 14),
            TextField(
              controller: _topicsController,
              enabled: !_saving,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Topics',
                hintText: 'Or type your own, separated by commas',
              ),
            ),
          ],
        ),
        _formSection(
          title: 'Languages you speak',
          children: [
            _suggestionChips(_languagesController, _suggestedLanguages),
            const SizedBox(height: 14),
            TextField(
              controller: _languagesController,
              enabled: !_saving,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Languages',
                hintText: 'Or type your own, separated by commas',
              ),
            ),
          ],
        ),
        _formSection(
          title: 'How will you use Friendify?',
          children: [
            _intentChoice(
              value: 'talk',
              icon: Icons.chat_bubble_outline_rounded,
              title: 'I want to talk',
              subtitle: 'Find people and start conversations.',
            ),
            const SizedBox(height: 8),
            _intentChoice(
              value: 'listen',
              icon: Icons.hearing_rounded,
              title: 'I want to listen',
              subtitle: 'Appear as a listener when you are available.',
            ),
            const SizedBox(height: 8),
            _intentChoice(
              value: 'both',
              icon: Icons.compare_arrows_rounded,
              title: 'Both',
              subtitle: 'Talk to people and be discoverable as a listener.',
            ),
          ],
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          decoration: AppPalette.elevatedCardDecoration(radius: 20),
          child: SwitchListTile(
            value: _callEnabled,
            onChanged: _saving
                ? null
                : (value) => setState(() => _callEnabled = value),
            contentPadding: EdgeInsets.zero,
            title: const Text('Voice calls', style: _sectionStyle),
            subtitle: const Text(
              'Turn off to use chat only for now.',
              style: _helperStyle,
            ),
          ),
        ),
      ],
    );
  }

  Widget _bottomBar(bool isLast) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.gutter,
          AppSpace.sm,
          AppSpace.gutter,
          AppSpace.lg,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: AppSpace.maxContentWidth),
            child: Row(
              children: [
                if (_page > 0) ...[
                  OutlinedButton(
                    onPressed: _saving ? null : _previous,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(92, AppSize.buttonLarge),
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(AppRadius.control + 2),
                      ),
                    ),
                    child: const Text(
                      'Back',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                ],
                Expanded(
                  child: AppPrimaryButton(
                    label: _saving
                        ? 'Saving...'
                        : isLast
                            ? 'Get started'
                            : 'Next',
                    onPressed: _saving ? null : _next,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _page == _formPage;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: AppPalette.pageBg,
        body: Stack(
          children: [
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AppBackdrop(),
            ),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _topBar(),
                  _progressBar(),
                  Expanded(
                    child: PageView(
                      controller: _controller,
                      onPageChanged: (i) => setState(() => _page = i),
                      children: [
                        _welcomePage(),
                        _trustPage(),
                        _profilePage(),
                      ],
                    ),
                  ),
                  _bottomBar(isLast),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
