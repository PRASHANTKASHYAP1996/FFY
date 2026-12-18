import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/constants/storage_paths.dart';
import '../core/theme/app_palette.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_type.dart';
import '../repositories/user_repository.dart';
import '../services/firestore_service.dart';
import '../shared/models/app_user_model.dart';
import '../shared/profile_basics.dart';
import '../widgets/ui/app_ui.dart';

/// What step 1 saved, so step 2 does not write back stale values.
class SavedProfileBasics {
  const SavedProfileBasics({
    required this.displayName,
    required this.gender,
    required this.country,
    required this.city,
  });

  final String displayName;
  final String gender;
  final String country;
  final String city;
}

/// "Step 1 of 2" bar shown on both setup steps.
class SetupProgress extends StatelessWidget {
  const SetupProgress({super.key, required this.step, this.trailing});

  final int step;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 48,
          child: Row(
            children: [
              Text(
                'Step $step of 2',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppPalette.blue,
                ),
              ),
              const Spacer(),
              if (trailing != null) trailing!,
            ],
          ),
        ),
        Row(
          children: [
            for (var i = 1; i <= 2; i++) ...[
              if (i > 1) const SizedBox(width: 8),
              Expanded(
                child: Container(
                  height: 5,
                  decoration: BoxDecoration(
                    color: i <= step ? AppPalette.blue : AppPalette.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Step 1 after sign up: photo, name, date of birth (18+, zodiac shown),
/// gender, "I am a", country and city.
class CreateProfileStep extends StatefulWidget {
  const CreateProfileStep({super.key, required this.me, required this.onSaved});

  final AppUserModel me;
  final ValueChanged<SavedProfileBasics> onSaved;

  @override
  State<CreateProfileStep> createState() => _CreateProfileStepState();
}

class _CreateProfileStepState extends State<CreateProfileStep> {
  static const int _maxPhotoBytes = 5 * 1024 * 1024;

  final TextEditingController _name = TextEditingController();
  final TextEditingController _city = TextEditingController();
  DateTime? _birthDate;
  String _gender = '';
  bool _genderChosen = false;
  String _occupation = '';
  String _country = ProfileBasics.defaultCountry;
  String _photoUrl = '';
  bool _uploading = false;
  bool _saving = false;

  String _toastText = '';
  bool _toastVisible = false;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    final me = widget.me;
    // Email sign-ups typed their name already; Google ones choose it here.
    if (_signedUpWithEmail()) _name.text = me.displayName.trim();
    _photoUrl = me.photoURL.trim();
    _city.text = me.city.trim();
    if (me.country.trim().isNotEmpty &&
        ProfileBasics.countries.contains(me.country.trim())) {
      _country = me.country.trim();
    }
    _birthDate = ProfileBasics.parseStored(me.birthDate);
    if (ProfileBasics.genders.contains(me.gender)) {
      _gender = me.gender;
      _genderChosen = true;
    }
    if (ProfileBasics.occupations.contains(me.occupation)) {
      _occupation = me.occupation;
    }
  }

  static bool _signedUpWithEmail() {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return true;
      return user.providerData.any((p) => p.providerId == 'password');
    } catch (_) {
      return true;
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _name.dispose();
    _city.dispose();
    super.dispose();
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() {
      _toastText = message;
      _toastVisible = true;
    });
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _toastVisible = false);
    });
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 25, 1, 1),
      firstDate: DateTime(now.year - 100),
      lastDate: now,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      helpText: 'Date of birth',
    );
    if (picked == null || !mounted) return;
    setState(() => _birthDate = picked);
    if (ProfileBasics.ageOn(picked, now) < ProfileBasics.minimumAge) {
      _showToast('You must be 18 or older to use Friendify.');
    }
  }

  Future<void> _pickPhoto() async {
    if (_uploading || _saving) return;
    setState(() => _uploading = true);
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1024,
        maxHeight: 1024,
      );
      if (picked == null) return;
      final size = await picked.length();
      if (size <= 0) throw StateError('That photo looks empty.');
      if (size >= _maxPhotoBytes) {
        throw StateError('Photo is too large. Choose one under 5 MB.');
      }
      final ref = FirebaseStorage.instance
          .ref()
          .child(StoragePaths.profilePhoto(FirestoreService.uid()));
      final meta = SettableMetadata(contentType: 'image/jpeg');
      if (kIsWeb) {
        await ref.putData(await picked.readAsBytes(), meta);
      } else {
        await ref.putFile(File(picked.path), meta);
      }
      final url = await ref.getDownloadURL();
      await UserRepository.instance.setPhotoUrl(url);
      if (mounted) setState(() => _photoUrl = url);
    } on StateError catch (e) {
      if (mounted) _showToast(e.message);
    } catch (_) {
      if (mounted) _showToast('Could not upload your photo. Try again.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _continue() async {
    if (_saving || _uploading) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      _showToast('Please enter your name.');
      return;
    }
    final dob = _birthDate;
    if (dob == null) {
      _showToast('Please add your date of birth.');
      return;
    }
    if (ProfileBasics.ageOn(dob, DateTime.now()) < ProfileBasics.minimumAge) {
      _showToast('You must be 18 or older to use Friendify.');
      return;
    }
    setState(() => _saving = true);
    final city = _city.text.trim();
    try {
      await UserRepository.instance.saveProfileBasics(
        displayName: name,
        birthDate: ProfileBasics.storeDate(dob),
        zodiac: ProfileBasics.zodiacFor(dob),
        gender: _gender,
        occupation: _occupation,
        country: _country,
        city: city,
      );
      if (!mounted) return;
      widget.onSaved(SavedProfileBasics(
        displayName: name,
        gender: _gender,
        country: _country,
        city: city,
      ));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showToast('Could not save. Please try again.');
    }
  }

  // ------------------------------------------------------------ pieces

  Widget _label(String text, {bool optional = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Text.rich(
        TextSpan(
          text: text,
          style: AppType.title.copyWith(fontSize: 14),
          children: [
            if (optional)
              const TextSpan(
                text: '  (optional)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w400,
                  color: AppPalette.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration(String hint, {Widget? suffix}) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: AppPalette.card,
      isDense: true,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      suffixIcon: suffix,
      enabledBorder: border(AppPalette.border),
      border: border(AppPalette.border),
      focusedBorder: border(AppPalette.blue, 1.5),
    );
  }

  Widget _chips(
    List<String> options, {
    required bool Function(String) isSelected,
    required ValueChanged<String> onTap,
  }) {
    return Wrap(
      spacing: 6,
      runSpacing: 0,
      children: [
        for (final option in options)
          AppTapArea(
            onTap: _saving ? null : () => onTap(option),
            child: Semantics(
              button: true,
              selected: isSelected(option),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: isSelected(option)
                      ? AppPalette.blue
                      : AppPalette.blueTint,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  option,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: isSelected(option) ? Colors.white : AppPalette.blue,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _photo() {
    final hasPhoto = _photoUrl.isNotEmpty;
    return Center(
      child: Semantics(
        button: true,
        label: hasPhoto ? 'Change photo' : 'Add a photo',
        excludeSemantics: true,
        child: InkWell(
          key: const ValueKey('create_profile_photo'),
          borderRadius: BorderRadius.circular(60),
          onTap: _pickPhoto,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              children: [
                SizedBox(
                  width: 76,
                  height: 76,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: AppPalette.blueTint,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppPalette.blue.withValues(alpha: 0.18),
                            width: 1.5,
                          ),
                          image: hasPhoto
                              ? DecorationImage(
                                  image: NetworkImage(_photoUrl),
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        child: _uploading
                            ? const Center(
                                child: SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: AppPalette.blue,
                                  ),
                                ),
                              )
                            : hasPhoto
                                ? null
                                : const Icon(Icons.person_rounded,
                                    size: 36, color: AppPalette.blue),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: AppPalette.blue,
                            shape: BoxShape.circle,
                            border:
                                Border.all(color: AppPalette.pageBg, width: 3),
                          ),
                          child: const Icon(Icons.photo_camera_rounded,
                              size: 14, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  hasPhoto ? 'Change photo' : 'Add a photo',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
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

  Widget _birthDateRow() {
    final dob = _birthDate;
    final age = dob == null ? null : ProfileBasics.ageOn(dob, DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              flex: 13,
              child: Semantics(
                button: true,
                label: dob == null
                    ? 'Date of birth, not set'
                    : 'Date of birth ${ProfileBasics.showDate(dob)}',
                excludeSemantics: true,
                child: InkWell(
                  key: const ValueKey('create_profile_birth_date'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: _saving ? null : _pickBirthDate,
                  child: InputDecorator(
                    decoration: _fieldDecoration('',
                        suffix: const Icon(Icons.calendar_today_rounded,
                            size: 18, color: AppPalette.textMuted)),
                    child: Text(
                      dob == null
                          ? 'DD / MM / YYYY'
                          : ProfileBasics.showDate(dob),
                      style: TextStyle(
                        fontSize: 15,
                        color: dob == null
                            ? AppPalette.textMuted
                            : AppPalette.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 7,
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppPalette.blueTint,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: dob == null
                    ? const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('Zodiac',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: AppPalette.textSecondary)),
                          Text('Auto from date',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppPalette.blue)),
                        ],
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('$age yrs',
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: AppPalette.textSecondary)),
                          Text(ProfileBasics.zodiacFor(dob),
                              style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppPalette.blue)),
                        ],
                      ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Only your age and zodiac are shown. You must be 18+.',
          style: TextStyle(fontSize: 11.5, color: AppPalette.textSecondary),
        ),
      ],
    );
  }

  Widget _toast() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        ignoring: !_toastVisible,
        child: AnimatedOpacity(
          opacity: _toastVisible ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: GestureDetector(
              onTap: () => setState(() => _toastVisible = false),
              child: Container(
                key: const ValueKey('create_profile_toast'),
                padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                decoration: BoxDecoration(
                  color: AppPalette.textPrimary,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 18,
                        offset: Offset(0, 6)),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_rounded,
                        size: 20, color: Color(0xFFEF5350)),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: AppSpace.md);
    return Stack(
      children: [
        // Button sits at the bottom when everything fits and the page
        // scrolls when it does not (no intrinsic measuring).
        LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpace.gutter, AppSpace.sm, AppSpace.gutter, AppSpace.lg),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SetupProgress(step: 1),
                        const SizedBox(height: AppSpace.lg),
                        const Text('Create your profile', style: AppType.h1),
                        const SizedBox(height: 4),
                        const Text(
                          'This is how people will see you on Friendify.',
                          style: AppType.bodySmall,
                        ),
                        const SizedBox(height: AppSpace.md),
                        _photo(),
                        const SizedBox(height: AppSpace.md),
                        _label('Your name'),
                        TextField(
                          key: const ValueKey('create_profile_name'),
                          controller: _name,
                          enabled: !_saving,
                          maxLength: 40,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.done,
                          style: const TextStyle(
                              fontSize: 15, color: AppPalette.textPrimary),
                          decoration: _fieldDecoration('e.g. Aarav'),
                        ),
                        gap,
                        _label('Date of birth'),
                        _birthDateRow(),
                        gap,
                        _label('Gender', optional: true),
                        _chips(
                          [
                            ...ProfileBasics.genders,
                            ProfileBasics.preferNotToSay
                          ],
                          isSelected: (g) =>
                              _genderChosen &&
                              (g == ProfileBasics.preferNotToSay
                                  ? _gender.isEmpty
                                  : _gender == g),
                          onTap: (g) => setState(() {
                            _genderChosen = true;
                            _gender =
                                g == ProfileBasics.preferNotToSay ? '' : g;
                          }),
                        ),
                        const SizedBox(height: 2),
                        _label('I am a', optional: true),
                        _chips(
                          ProfileBasics.occupations,
                          isSelected: (o) => _occupation == o,
                          onTap: (o) => setState(
                              () => _occupation = _occupation == o ? '' : o),
                        ),
                        const SizedBox(height: 2),
                        _label('Country and city', optional: true),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: const ValueKey('create_profile_country'),
                                initialValue: _country,
                                isExpanded: true,
                                decoration: _fieldDecoration('Country'),
                                // Theme text so the picked country uses the app font.
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyLarge!
                                    .copyWith(
                                        fontSize: 15,
                                        color: AppPalette.textPrimary),
                                items: [
                                  for (final c in ProfileBasics.countries)
                                    DropdownMenuItem(value: c, child: Text(c)),
                                ],
                                onChanged: _saving
                                    ? null
                                    : (v) => setState(() => _country =
                                        v ?? ProfileBasics.defaultCountry),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                key: const ValueKey('create_profile_city'),
                                controller: _city,
                                enabled: !_saving,
                                maxLength: 40,
                                textCapitalization: TextCapitalization.words,
                                style: const TextStyle(
                                    fontSize: 15,
                                    color: AppPalette.textPrimary),
                                decoration: _fieldDecoration('City'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.lg),
                      child: AppPrimaryButton(
                        key: const ValueKey('create_profile_continue'),
                        label: 'Continue',
                        loading: _saving,
                        onPressed: _continue,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        _toast(),
      ],
    );
  }
}
