import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/constants/legal_links.dart';
import '../core/theme/app_palette.dart';
import '../repositories/user_repository.dart';
import '../shared/app_toast.dart';
import '../shared/models/app_user_model.dart';
import '../shared/profile_basics.dart';
import 'create_profile_step.dart';
import 'profile_screen.dart';
import '../shared/safe_sign_out.dart';

/// True when [me] has a valid stored date of birth.
bool hasStoredBirthDate(AppUserModel me) =>
    ProfileBasics.parseStored(me.birthDate) != null;

/// True when [me] has a stored date of birth under the minimum age.
bool isStoredUnderAge(AppUserModel me) {
  final dob = ProfileBasics.parseStored(me.birthDate);
  if (dob == null) return false;
  return ProfileBasics.ageOn(dob, DateTime.now()) < ProfileBasics.minimumAge;
}

/// Shown when an account has no date of birth (for example after a
/// reinstall that skipped setup). The app opens only after it is added.
class AgeGateScreen extends StatefulWidget {
  const AgeGateScreen({super.key, required this.me});

  final AppUserModel me;

  @override
  State<AgeGateScreen> createState() => _AgeGateScreenState();
}

class _AgeGateScreenState extends State<AgeGateScreen> {
  DateTime? _dob;
  bool _missing = false;
  bool _saving = false;

  Future<void> _pick() async {
    final picked = await pickBirthDate(context, _dob);
    if (picked == null || !mounted) return;
    setState(() {
      _dob = picked;
      _missing = false;
    });
  }

  Future<void> _continue() async {
    final dob = _dob;
    if (dob == null) {
      setState(() => _missing = true);
      showAppToast(context, 'Please add your date of birth.');
      return;
    }
    setState(() => _saving = true);
    final me = widget.me;
    try {
      // Saved even when under 18, so the app keeps showing the adults-only
      // screen on every device.
      await UserRepository.instance.saveProfileBasics(
        displayName: me.displayName,
        birthDate: ProfileBasics.storeDate(dob),
        zodiac: me.zodiac.isNotEmpty ? me.zodiac : ProfileBasics.zodiacFor(dob),
        gender: me.gender,
        occupation: me.occupation,
        country: me.country,
        state: me.state,
        city: me.city,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppToast(
          context, 'Couldn\u2019t save. Check your internet and try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final dob = _dob;
    final age = dob == null ? null : ProfileBasics.ageOn(dob, DateTime.now());
    return Scaffold(
      key: const ValueKey('age_gate_screen'),
      backgroundColor: AppPalette.pageBg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            children: [
              const Spacer(flex: 2),
              const _AgeBadge(color: AppPalette.blue, bg: AppPalette.blueTint),
              const SizedBox(height: 18),
              const Text(
                'Confirm your age',
                style: TextStyle(
                  color: AppPalette.textPrimary,
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Friendify is for adults 18 and over. Add your date of birth '
                'to continue.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppPalette.textSecondary,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 22),
              Container(
                decoration: BoxDecoration(
                  color: AppPalette.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppPalette.border),
                ),
                child: ProfileDetailRow(
                  key: const ValueKey('age_gate_birth_date'),
                  icon: Icons.cake_rounded,
                  label: 'Date of birth',
                  hint: 'Day / Month / Year',
                  value: dob == null
                      ? ''
                      : '${ProfileBasics.showDateShort(dob)}  \u00B7  $age yrs',
                  onTap: _saving ? null : _pick,
                  missing: _missing,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Only your age is shown, never your full date.',
                style: TextStyle(color: AppPalette.textMuted, fontSize: 12),
              ),
              const Spacer(flex: 3),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  key: const ValueKey('age_gate_continue'),
                  onPressed: _saving ? null : _continue,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppPalette.blue,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    _saving ? 'Saving...' : 'Continue',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                key: const ValueKey('age_gate_log_out'),
                onPressed:
                    _saving ? null : () => safeSignOut(allowDuringCall: true),
                child: const Text(
                  'Log out',
                  style: TextStyle(
                    color: AppPalette.blue,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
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

/// Shown when the saved date of birth is under 18.
class UnderAgeScreen extends StatelessWidget {
  const UnderAgeScreen({super.key});

  static const Color _red = Color(0xFFD64550);

  Future<void> _contactSupport(BuildContext context) async {
    final url = LegalLinks.validSupportUrl;
    var opened = false;
    if (url.isNotEmpty) {
      try {
        opened = await launchUrl(Uri.parse(url),
            mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened && context.mounted) {
      showAppToast(context, 'Couldn\u2019t open the support page right now.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('under_age_screen'),
      backgroundColor: AppPalette.pageBg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            children: [
              const Spacer(flex: 2),
              const _AgeBadge(color: _red, bg: Color(0xFFFDE8EC)),
              const SizedBox(height: 18),
              const Text(
                'Friendify is for adults',
                style: TextStyle(
                  color: AppPalette.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'You need to be 18 or older to use Friendify. If you entered '
                'the wrong date, contact support.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppPalette.textSecondary,
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              const Spacer(flex: 3),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: OutlinedButton(
                  key: const ValueKey('under_age_support'),
                  onPressed: () => _contactSupport(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppPalette.blue,
                    side: const BorderSide(color: AppPalette.blue, width: 1.5),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Contact support',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  key: const ValueKey('under_age_log_out'),
                  onPressed: () => safeSignOut(allowDuringCall: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppPalette.blue,
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Log out',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                key: const ValueKey('under_age_delete'),
                onPressed: () =>
                    showMyProfileSheet(context, MyProfileSheet.deleteAccount),
                child: const Text(
                  'Delete my account',
                  style: TextStyle(
                    color: _red,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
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

class _AgeBadge extends StatelessWidget {
  const _AgeBadge({required this.color, required this.bg});

  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: 36,
      backgroundColor: bg,
      child: Text(
        '18+',
        style: TextStyle(
          color: color,
          fontSize: 22,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
