import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_palette.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_type.dart';
import '../repositories/user_repository.dart';
import '../shared/models/app_user_model.dart';
import '../widgets/ui/app_ui.dart';

/// One fixed screen shown right after sign up: talk, listen or both, plus
/// topics and languages as tap chips. Skippable. Saved to the new account.
class QuickSetupScreen extends StatefulWidget {
  const QuickSetupScreen({
    super.key,
    required this.me,
    required this.onDone,
  });

  final AppUserModel me;
  final VoidCallback onDone;

  static const String _pendingKey = 'quick_setup_pending';

  static Future<void> markPending() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_pendingKey, true);
  }

  static Future<void> clearPending() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_pendingKey);
  }

  static Future<bool> isPending() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_pendingKey) ?? false;
  }

  // Topic wording contains the Discover mood keywords (lonely, stress, work,
  // breakup, relationship) so listeners show up for matching moods.
  static const List<String> topics = <String>[
    'Loneliness',
    'Stress & anxiety',
    'Work & career',
    'Relationships',
    'Breakup',
    'Family',
    'Study & exams',
    'Just listening',
  ];

  static const List<String> languages = <String>[
    'English',
    'Hindi',
    'Tamil',
    'Telugu',
    'Bengali',
    'Marathi',
    'Kannada',
    'Punjabi',
  ];

  @override
  State<QuickSetupScreen> createState() => _QuickSetupScreenState();
}

class _QuickSetupScreenState extends State<QuickSetupScreen> {
  /// Everyone can talk and listen. This only decides whether incoming
  /// calls ring now; it can be changed any time in Settings.
  bool _receiveCalls = true;
  final Set<String> _topics = <String>{};
  final Set<String> _languages = <String>{'English'};
  bool _saving = false;

  /// Short phone: tighter spacing so everything fits without scrolling.
  bool _compact = false;

  String get _firstName {
    final name = widget.me.displayName.trim();
    if (name.isEmpty) return 'there';
    return name.split(RegExp(r'\s+')).first;
  }

  Future<void> _finish({required bool save}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final repo = UserRepository.instance;
      if (save) {
        final me = widget.me;
        await repo.updateProfile(
          displayName: me.displayName,
          bio: me.bio,
          gender: me.gender,
          city: me.city,
          state: me.state,
          country: me.country,
          topics: _topics.toList(),
          languages: _languages.toList(),
        );
      }
      // Everyone is a listener; the switch only sets availability.
      await repo.setListenerMode(true);
      if (widget.me.listenerRate <= 0) await repo.setListenerRate(5);
      if (!_receiveCalls) await repo.setAvailability(false);
      await QuickSetupScreen.clearPending();
      if (!mounted) return;
      widget.onDone();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Please try again.')),
      );
    }
  }

  Widget _receiveCallsCard() {
    final rate = widget.me.listenerRate > 0 ? widget.me.listenerRate : 5;
    return Container(
      padding: EdgeInsets.fromLTRB(
        AppSpace.lg,
        _compact ? AppSpace.sm : AppSpace.md,
        AppSpace.sm,
        _compact ? AppSpace.sm : AppSpace.md,
      ),
      decoration: AppPalette.cardDecoration(radius: AppRadius.card),
      child: Row(
        children: [
          const AppIconTile(icon: Icons.phone_in_talk_rounded),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Receive calls', style: AppType.title),
                const SizedBox(height: 2),
                Text(
                  _receiveCalls
                      ? 'Listen and earn ₹$rate/min'
                      : 'Off. Turn on anytime in Settings',
                  style: AppType.bodySmall,
                ),
              ],
            ),
          ),
          Semantics(
              label: 'Receive calls',
              child: Switch(
                key: const ValueKey('quick_setup_receive_calls_switch'),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                value: _receiveCalls,
                onChanged:
                    _saving ? null : (v) => setState(() => _receiveCalls = v),
              )),
        ],
      ),
    );
  }

  Widget _chips(List<String> options, Set<String> selected) {
    return Wrap(
      spacing: 8,
      // Each chip sits in a 48-tall touch area, which also spaces the rows.
      runSpacing: 0,
      children: [
        for (final option in options)
          AppTapArea(
            onTap: _saving
                ? null
                : () => setState(() {
                      if (!selected.remove(option)) selected.add(option);
                    }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: _compact ? 6 : 8,
              ),
              decoration: BoxDecoration(
                color: selected.contains(option)
                    ? AppPalette.blue
                    : AppPalette.blueTint,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Text(
                option,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: selected.contains(option)
                      ? Colors.white
                      : AppPalette.blue,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.sm),
        child: Text(text, style: AppType.title),
      );

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppPalette.overlayLight,
      child: Scaffold(
        backgroundColor: AppPalette.pageBg,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              _compact = constraints.maxHeight < 700;
              final gap = _compact ? AppSpace.md : AppSpace.xl;
              return SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.gutter,
                      AppSpace.sm,
                      AppSpace.gutter,
                      AppSpace.lg,
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              key: const ValueKey('quick_setup_skip_button'),
                              onPressed:
                                  _saving ? null : () => _finish(save: false),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              child: const Text('Skip'),
                            ),
                          ),
                          Text('Hi $_firstName', style: AppType.h1),
                          if (!_compact) ...[
                            const SizedBox(height: 4),
                            const Text(
                              'Two quick taps and you are in.',
                              style: AppType.body,
                            ),
                          ],
                          SizedBox(height: gap),
                          _receiveCallsCard(),
                          SizedBox(height: gap),
                          _label('Topics I like to talk about'),
                          _chips(QuickSetupScreen.topics, _topics),
                          SizedBox(height: gap),
                          _label('Languages I speak'),
                          _chips(QuickSetupScreen.languages, _languages),
                          const Spacer(),
                          const SizedBox(height: AppSpace.lg),
                          AppPrimaryButton(
                            key: const ValueKey('quick_setup_start_button'),
                            label: 'Continue',
                            loading: _saving,
                            onPressed: _languages.isEmpty
                                ? null
                                : () => _finish(save: true),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
