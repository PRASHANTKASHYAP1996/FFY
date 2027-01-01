import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/cupertino.dart';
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
import '../shared/places.dart';
import '../shared/profile_basics.dart';
import '../widgets/ui/app_ui.dart';

/// What step 1 saved, so step 2 does not write back stale values.
class SavedProfileBasics {
  const SavedProfileBasics({
    required this.displayName,
    required this.gender,
    required this.country,
    required this.state,
    required this.city,
  });

  final String displayName;
  final String gender;
  final String country;
  final String state;
  final String city;
}

/// "Step 1 of 2" bar shown on both setup steps.
class SetupProgress extends StatelessWidget {
  const SetupProgress(
      {super.key, required this.step, this.leading, this.trailing});

  final int step;
  final Widget? leading;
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
              if (leading != null) leading!,
              Expanded(
                child: Text(
                  'Step $step of 2',
                  textAlign:
                      leading != null ? TextAlign.center : TextAlign.start,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.blue,
                  ),
                ),
              ),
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

/// Step 1 after sign up, on one screen: photo, first and last name, then
/// tap rows for date of birth, place, zodiac, gender and "I am a". Each row
/// opens a floating popup that fades away once you choose.
class CreateProfileStep extends StatefulWidget {
  const CreateProfileStep({super.key, required this.me, required this.onSaved});

  final AppUserModel me;
  final ValueChanged<SavedProfileBasics> onSaved;

  @override
  State<CreateProfileStep> createState() => _CreateProfileStepState();
}

const Color _missingRed = Color(0xFFC8363B);

class _CreateProfileStepState extends State<CreateProfileStep> {
  static const int _maxPhotoBytes = 5 * 1024 * 1024;

  final TextEditingController _first = TextEditingController();
  final TextEditingController _last = TextEditingController();
  DateTime? _birthDate;
  String _zodiac = '';
  String _gender = '';
  bool _genderChosen = false;
  String _occupation = '';
  String _city = '';
  String _state = '';
  String _country = '';
  String _photoUrl = '';
  bool _uploading = false;
  bool _saving = false;

  // Marked red after Continue finds them missing.
  bool _nameMissing = false;
  bool _dobMissing = false;

  String _toastText = '';
  bool _toastVisible = false;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    final me = widget.me;
    // Email sign-ups typed their name already; Google ones choose it here.
    if (_signedUpWithEmail() && me.displayName.trim().isNotEmpty) {
      final parts = me.displayName.trim().split(RegExp(r'\s+'));
      _first.text = parts.first;
      if (parts.length > 1) _last.text = parts.sublist(1).join(' ');
    }
    _photoUrl = me.photoURL.trim();
    _city = me.city.trim();
    _state = me.state.trim();
    _country = me.country.trim();
    _birthDate = ProfileBasics.parseStored(me.birthDate);
    _zodiac = ProfileBasics.zodiacSigns.contains(me.zodiac)
        ? me.zodiac
        : (_birthDate == null ? '' : ProfileBasics.zodiacFor(_birthDate!));
    if (ProfileBasics.genders.contains(me.gender)) {
      _gender = me.gender;
      _genderChosen = true;
    }
    if (ProfileBasics.occupations.contains(me.occupation)) {
      _occupation = me.occupation;
    }
    _first.addListener(_clearNameMissing);
  }

  void _clearNameMissing() {
    if (_nameMissing && _first.text.trim().length >= 2) {
      setState(() => _nameMissing = false);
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
    _first.dispose();
    _last.dispose();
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

  String get _placeLabel => placeLabel(_city, _state, _country);

  // ------------------------------------------------------------ popups

  Future<void> _openBirthDate() async {
    FocusScope.of(context).unfocus();
    final picked = await pickBirthDate(context, _birthDate);
    if (picked == null || !mounted) return;
    setState(() {
      _birthDate = picked;
      _dobMissing = false;
      _zodiac = ProfileBasics.zodiacFor(picked);
    });
    if (ProfileBasics.ageOn(picked, DateTime.now()) <
        ProfileBasics.minimumAge) {
      setState(() => _dobMissing = true);
      _showToast('You must be 18 or older to use Friendify.');
    }
  }

  Future<void> _openPlace() async {
    FocusScope.of(context).unfocus();
    final picked = await pickPlace(context);
    if (picked == null || !mounted) return;
    setState(() {
      _city = picked.city;
      _state = picked.region;
      _country = picked.country;
    });
  }

  Future<void> _openZodiac() async {
    FocusScope.of(context).unfocus();
    final picked =
        await pickZodiac(context, selected: _zodiac, birthDate: _birthDate);
    if (picked == null || !mounted) return;
    setState(() => _zodiac = picked);
  }

  Future<void> _openGender() async {
    FocusScope.of(context).unfocus();
    final picked =
        await pickGender(context, current: _gender, chosen: _genderChosen);
    if (picked == null || !mounted) return;
    setState(() {
      _genderChosen = true;
      _gender = picked;
    });
  }

  Future<void> _openOccupation() async {
    FocusScope.of(context).unfocus();
    final picked = await pickOccupation(context, selected: _occupation);
    if (picked == null || !mounted) return;
    setState(() => _occupation = picked);
  }

  // ------------------------------------------------------------ actions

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
    FocusScope.of(context).unfocus();
    final first = _first.text.trim();
    final last = _last.text.trim();
    final dob = _birthDate;
    final nameBad = first.characters
            .where(
                (c) => c.trim().isNotEmpty && !RegExp(r'[0-9.,_-]').hasMatch(c))
            .length <
        2;
    setState(() {
      _nameMissing = nameBad;
      _dobMissing = dob == null;
    });
    if (first.isEmpty) {
      _showToast('Please enter your first name.');
      return;
    }
    if (nameBad) {
      _showToast('First name needs at least 2 letters.');
      return;
    }
    if (dob == null) {
      _showToast('Please add your date of birth.');
      return;
    }
    if (ProfileBasics.ageOn(dob, DateTime.now()) < ProfileBasics.minimumAge) {
      setState(() => _dobMissing = true);
      _showToast('You must be 18 or older to use Friendify.');
      return;
    }
    setState(() => _saving = true);
    final name = last.isEmpty ? first : '$first $last';
    try {
      await UserRepository.instance.saveProfileBasics(
        displayName: name,
        birthDate: ProfileBasics.storeDate(dob),
        zodiac: _zodiac,
        gender: _gender,
        occupation: _occupation,
        country: _country,
        state: _state,
        city: _city,
      );
      if (!mounted) return;
      // This page stays alive behind the next one: Back returns to it.
      setState(() => _saving = false);
      widget.onSaved(SavedProfileBasics(
        displayName: name,
        gender: _gender,
        country: _country,
        state: _state,
        city: _city,
      ));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showToast('Could not save. Please try again.');
    }
  }

  // ------------------------------------------------------------ pieces

  InputDecoration _fieldDecoration(String hint, {bool missing = false}) {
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
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      enabledBorder:
          border(missing ? _missingRed : AppPalette.border, missing ? 1.5 : 1),
      border: border(AppPalette.border),
      focusedBorder: border(missing ? _missingRed : AppPalette.blue, 1.5),
    );
  }

  Widget _nameField(String label, TextEditingController c, String hint,
      {required Key key, bool missing = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: AppType.title
                .copyWith(fontSize: 14, color: missing ? _missingRed : null)),
        const SizedBox(height: 6),
        TextField(
          key: key,
          controller: c,
          enabled: !_saving,
          maxLength: 24,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          style: const TextStyle(fontSize: 15, color: AppPalette.textPrimary),
          decoration: _fieldDecoration(hint, missing: missing),
        ),
      ],
    );
  }

  Widget _detailsCard(double rowHeight) {
    final dob = _birthDate;
    final age = dob == null ? null : ProfileBasics.ageOn(dob, DateTime.now());
    final rows = <Widget>[
      ProfileDetailRow(
        key: const ValueKey('create_profile_birth_date'),
        icon: Icons.cake_rounded,
        label: 'Date of birth',
        hint: 'Day / Month / Year',
        value: dob == null
            ? ''
            : '${ProfileBasics.showDateShort(dob)}  \u00B7  $age yrs',
        onTap: _saving ? null : _openBirthDate,
        height: rowHeight,
        missing: _dobMissing,
      ),
      ProfileDetailRow(
        key: const ValueKey('create_profile_place'),
        icon: Icons.location_on_outlined,
        label: 'Place',
        hint: 'Search your city (optional)',
        value: _placeLabel,
        onTap: _saving ? null : _openPlace,
        height: rowHeight,
      ),
      ProfileDetailRow(
        key: const ValueKey('create_profile_zodiac'),
        icon: Icons.auto_awesome_rounded,
        label: 'Zodiac sign',
        hint: 'Choose your sign',
        value: _zodiac,
        onTap: _saving ? null : _openZodiac,
        height: rowHeight,
      ),
      ProfileDetailRow(
        key: const ValueKey('create_profile_gender'),
        icon: Icons.wc_rounded,
        label: 'Gender',
        hint: 'Choose (optional)',
        value: genderLabel(_gender, chosen: _genderChosen),
        onTap: _saving ? null : _openGender,
        height: rowHeight,
      ),
      ProfileDetailRow(
        key: const ValueKey('create_profile_occupation'),
        icon: Icons.work_rounded,
        label: 'I am a',
        hint: 'Choose (optional)',
        value: _occupation,
        onTap: _saving ? null : _openOccupation,
        height: rowHeight,
      ),
    ];
    return ProfileDetailsCard(children: rows);
  }

  Widget _photo({double size = 72}) {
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
                  width: size + 4,
                  height: size + 4,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: size,
                        height: size,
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
                                : Icon(Icons.person_rounded,
                                    size: size / 2, color: AppPalette.blue),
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
    return Stack(
      children: [
        LayoutBuilder(builder: (context, constraints) {
          // One screen, no scrolling: smaller photo and rows on short phones.
          final compact = constraints.maxHeight < 700;
          final rowHeight = compact ? 50.0 : 58.0;
          return SingleChildScrollView(
            // Only moves if text is made very large in phone settings.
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
                        SizedBox(height: compact ? AppSpace.sm : AppSpace.lg),
                        if (compact)
                          // Short phone: photo beside the title.
                          Row(
                            children: [
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Create your profile',
                                        style: AppType.h1),
                                    SizedBox(height: 2),
                                    Text(
                                      'How people will see you.',
                                      style: AppType.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              _photo(size: 52),
                            ],
                          )
                        else ...[
                          const Text('Create your profile', style: AppType.h1),
                          const SizedBox(height: 4),
                          const Text(
                            'This is how people will see you on Friendify.',
                            style: AppType.bodySmall,
                          ),
                          const SizedBox(height: AppSpace.md),
                          _photo(),
                        ],
                        SizedBox(height: compact ? AppSpace.sm : AppSpace.md),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _nameField(
                                  'First name', _first, 'e.g. Aarav',
                                  key: const ValueKey('create_profile_name'),
                                  missing: _nameMissing),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _nameField(
                                  'Last name', _last, 'e.g. Sharma',
                                  key: const ValueKey(
                                      'create_profile_last_name')),
                            ),
                          ],
                        ),
                        SizedBox(height: compact ? AppSpace.md : AppSpace.lg),
                        _detailsCard(rowHeight),
                        const SizedBox(height: 8),
                        const Text(
                          'Only your age and zodiac are shown. 18+ only.',
                          style: TextStyle(
                              fontSize: 11.5, color: AppPalette.textSecondary),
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
          );
        }),
        _toast(),
      ],
    );
  }
}

// ---------------------------------------------------------------- popups

/// One tap row: icon, small label, value (or hint), chevron.
class ProfileDetailRow extends StatelessWidget {
  const ProfileDetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.hint,
    required this.value,
    required this.onTap,
    this.height = 58,
    this.missing = false,
  });

  final IconData icon;
  final String label;
  final String hint;
  final String value;
  final VoidCallback? onTap;
  final double height;
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final hasValue = value.isNotEmpty;
    return Semantics(
      button: true,
      label: hasValue ? '$label, $value' : '$label, $hint',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: missing
                        ? _missingRed.withValues(alpha: 0.1)
                        : AppPalette.blueTint,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon,
                      size: 18, color: missing ? _missingRed : AppPalette.blue),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color:
                              missing ? _missingRed : AppPalette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        hasValue ? value : hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight:
                              hasValue ? FontWeight.w600 : FontWeight.w400,
                          color: hasValue
                              ? AppPalette.textPrimary
                              : AppPalette.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded,
                    size: 22, color: AppPalette.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// White rounded card holding [ProfileDetailRow]s with thin dividers.
class ProfileDetailsCard extends StatelessWidget {
  const ProfileDetailsCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppPalette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
        side: const BorderSide(color: AppPalette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              const Divider(
                  height: 1,
                  thickness: 1,
                  indent: 60,
                  color: AppPalette.divider),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Day / Month / Year wheels in a floating popup.
Future<DateTime?> pickBirthDate(BuildContext context, DateTime? initial) =>
    showFloatingPopup<DateTime>(
      context: context,
      title: 'Date of birth',
      popupKey: const ValueKey('create_profile_dob_popup'),
      child: _BirthDateWheels(initial: initial),
    );

/// City search over the built-in list.
Future<Place?> pickPlace(BuildContext context) => showFloatingPopup<Place>(
      context: context,
      title: 'Place',
      popupKey: const ValueKey('create_profile_place_popup'),
      alignTop: true,
      child: const _PlaceSearch(),
    );

/// 12 zodiac tiles; the sign for [birthDate] is noted as suggested.
Future<String?> pickZodiac(BuildContext context,
        {required String selected, DateTime? birthDate}) =>
    showFloatingPopup<String>(
      context: context,
      title: 'Zodiac sign',
      popupKey: const ValueKey('create_profile_zodiac_popup'),
      child: _TileGrid(
        options: ProfileBasics.zodiacSigns,
        subtitles: ProfileBasics.zodiacRanges,
        selected: selected,
        tileHeight: 54,
        footer: birthDate == null
            ? null
            : '${ProfileBasics.zodiacFor(birthDate)} is suggested from your date of birth.',
      ),
    );

/// Gender tiles. Returns the stored value ('' for Prefer not to say).
Future<String?> pickGender(BuildContext context,
    {required String current, required bool chosen}) async {
  final picked = await showFloatingPopup<String>(
    context: context,
    title: 'Gender',
    popupKey: const ValueKey('create_profile_gender_popup'),
    child: _TileGrid(
      options: const [...ProfileBasics.genders, ProfileBasics.preferNotToSay],
      icons: const [
        Icons.male_rounded,
        Icons.female_rounded,
        Icons.transgender_rounded,
        Icons.visibility_off_rounded,
      ],
      columns: 2,
      selected: !chosen
          ? ''
          : (current.isEmpty ? ProfileBasics.preferNotToSay : current),
      tileHeight: 60,
    ),
  );
  if (picked == null) return null;
  return picked == ProfileBasics.preferNotToSay ? '' : picked;
}

/// Shown text for a stored gender ('' after a choice = Prefer not to say).
String genderLabel(String gender, {required bool chosen}) =>
    !chosen ? '' : (gender.isEmpty ? ProfileBasics.preferNotToSay : gender);

/// "I am a" tiles. Tapping the chosen tile again returns '' (cleared).
Future<String?> pickOccupation(BuildContext context,
    {required String selected}) async {
  final picked = await showFloatingPopup<String>(
    context: context,
    title: 'I am a',
    popupKey: const ValueKey('create_profile_occupation_popup'),
    child: _TileGrid(
      options: ProfileBasics.occupations,
      icons: const [
        Icons.school_rounded,
        Icons.work_rounded,
        Icons.storefront_rounded,
        Icons.laptop_mac_rounded,
        Icons.medical_services_rounded,
        Icons.menu_book_rounded,
        Icons.palette_rounded,
        Icons.account_balance_rounded,
        Icons.home_rounded,
        Icons.travel_explore_rounded,
        Icons.elderly_rounded,
        Icons.more_horiz_rounded,
      ],
      selected: selected,
      tileHeight: 76,
    ),
  );
  if (picked == null) return null;
  return picked == selected ? '' : picked;
}

/// "New Delhi, Delhi, India" from stored parts.
String placeLabel(String city, String state, String country) {
  if (city.trim().isEmpty) return '';
  final rest = [state.trim(), country.trim()]
      .where((e) => e.isNotEmpty && e != city.trim())
      .join(', ');
  return rest.isEmpty ? city.trim() : '${city.trim()}, $rest';
}

/// Floating popup over a dimmed screen. It fades and grows in, and fades
/// out when a choice is made (Navigator.pop with the value).
Future<T?> showFloatingPopup<T>({
  required BuildContext context,
  required String title,
  required Widget child,
  Key? popupKey,
  bool alignTop = false,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: const Color(0x73000000),
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (context, _, __) {
      final media = MediaQuery.of(context);
      return SafeArea(
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
          child: Align(
            alignment: alignTop ? const Alignment(0, -0.8) : Alignment.center,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Material(
                  key: popupKey,
                  color: AppPalette.pageBg,
                  elevation: 12,
                  shadowColor: const Color(0x55000000),
                  borderRadius: BorderRadius.circular(24),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 10, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(title,
                                    style: AppType.title.copyWith(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700)),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close_rounded, size: 20),
                              color: AppPalette.blue,
                              style: IconButton.styleFrom(
                                backgroundColor: AppPalette.blueTint,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: child,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final curved =
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Grid of choice tiles. Tapping one shows it chosen for a moment, then
/// closes the popup with that value.
class _TileGrid extends StatefulWidget {
  const _TileGrid({
    required this.options,
    required this.selected,
    required this.tileHeight,
    this.icons,
    this.subtitles,
    this.columns = 3,
    this.footer,
  });

  final List<String> options;
  final List<IconData>? icons;
  final List<String>? subtitles;
  final String selected;
  final double tileHeight;
  final int columns;
  final String? footer;

  @override
  State<_TileGrid> createState() => _TileGridState();
}

class _TileGridState extends State<_TileGrid> {
  late String _selected = widget.selected;
  bool _closing = false;

  Future<void> _choose(String value) async {
    if (_closing) return;
    _closing = true;
    setState(() => _selected = value);
    await Future<void>.delayed(const Duration(milliseconds: 140));
    if (mounted) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.options.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var start = 0; start < n; start += widget.columns)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                for (var k = 0; k < widget.columns; k++) ...[
                  if (k > 0) const SizedBox(width: 8),
                  Expanded(
                    child: start + k < n ? _tile(start + k) : const SizedBox(),
                  ),
                ],
              ],
            ),
          ),
        if (widget.footer != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              widget.footer!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 12, color: AppPalette.textSecondary),
            ),
          ),
      ],
    );
  }

  Widget _tile(int i) {
    final option = widget.options[i];
    final on = option == _selected;
    final icon = widget.icons?[i];
    final sub = widget.subtitles?[i];
    final fg = on ? Colors.white : AppPalette.textPrimary;
    final iconColor = on ? Colors.white : AppPalette.blue;
    final Widget content;
    if (widget.columns == 2 && icon != null) {
      content = Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 8),
          Flexible(
            child: Text(option,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 13,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: fg)),
          ),
        ],
      );
    } else {
      content = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: on
                    ? Colors.white.withValues(alpha: 0.16)
                    : AppPalette.blueTint,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 16, color: iconColor),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            option,
            maxLines: 2,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: icon != null ? 11 : 13.5,
              height: 1.15,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
          if (sub != null)
            Text(
              sub,
              maxLines: 1,
              style: TextStyle(
                fontSize: 9.5,
                color: on
                    ? Colors.white.withValues(alpha: 0.85)
                    : AppPalette.textSecondary,
              ),
            ),
        ],
      );
    }
    return Semantics(
      button: true,
      selected: on,
      label: option,
      excludeSemantics: true,
      child: Material(
        color: on ? AppPalette.blue : AppPalette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: on ? AppPalette.blue : AppPalette.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('popup_option_$option'),
          onTap: () => _choose(option),
          child: SizedBox(
            height: widget.tileHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// Day, Month and Year wheels side by side, then Done.
class _BirthDateWheels extends StatefulWidget {
  const _BirthDateWheels({this.initial});

  final DateTime? initial;

  @override
  State<_BirthDateWheels> createState() => _BirthDateWheelsState();
}

class _BirthDateWheelsState extends State<_BirthDateWheels> {
  late final int _lastYear = DateTime.now().year;
  late final int _firstYear = _lastYear - 100;
  late int _day = widget.initial?.day ?? 1;
  late int _month = widget.initial?.month ?? 1;
  late int _year = widget.initial?.year ?? (_lastYear - 25);
  late final FixedExtentScrollController _dayC =
      FixedExtentScrollController(initialItem: _day - 1);
  late final FixedExtentScrollController _monthC =
      FixedExtentScrollController(initialItem: _month - 1);
  late final FixedExtentScrollController _yearC =
      FixedExtentScrollController(initialItem: _year - _firstYear);

  int get _daysInMonth => DateTime(_year, _month + 1, 0).day;

  @override
  void dispose() {
    _dayC.dispose();
    _monthC.dispose();
    _yearC.dispose();
    super.dispose();
  }

  Widget _wheel({
    required Key key,
    required FixedExtentScrollController controller,
    required int count,
    required String Function(int) label,
    required ValueChanged<int> onChanged,
    required String semantics,
  }) {
    return Semantics(
      label: semantics,
      child: CupertinoPicker(
        key: key,
        scrollController: controller,
        itemExtent: 40,
        squeeze: 1.1,
        diameterRatio: 1.6,
        selectionOverlay: const SizedBox.shrink(),
        onSelectedItemChanged: onChanged,
        children: [
          for (var i = 0; i < count; i++)
            Center(
              child: Text(
                label(i),
                // App font, not the iOS system font.
                style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.textPrimary,
                    ),
              ),
            ),
        ],
      ),
    );
  }

  void _fixDay() {
    if (_day > _daysInMonth) {
      _day = _daysInMonth;
      _dayC.jumpToItem(_day - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 200,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 42,
                decoration: BoxDecoration(
                  color: AppPalette.blueTint,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: _wheel(
                      key: const ValueKey('dob_day_wheel'),
                      controller: _dayC,
                      count: 31,
                      label: (i) => '${i + 1}',
                      semantics: 'Day',
                      onChanged: (i) => setState(() {
                        _day = i + 1;
                        _fixDay();
                      }),
                    ),
                  ),
                  Expanded(
                    flex: 5,
                    child: _wheel(
                      key: const ValueKey('dob_month_wheel'),
                      controller: _monthC,
                      count: 12,
                      label: (i) => ProfileBasics.months[i],
                      semantics: 'Month',
                      onChanged: (i) => setState(() {
                        _month = i + 1;
                        _fixDay();
                      }),
                    ),
                  ),
                  Expanded(
                    flex: 5,
                    child: _wheel(
                      key: const ValueKey('dob_year_wheel'),
                      controller: _yearC,
                      count: _lastYear - _firstYear + 1,
                      label: (i) => '${_firstYear + i}',
                      semantics: 'Year',
                      onChanged: (i) => setState(() {
                        _year = _firstYear + i;
                        _fixDay();
                      }),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppPrimaryButton(
          key: const ValueKey('dob_done'),
          label: 'Done',
          onPressed: () => Navigator.of(context)
              .pop(DateTime(_year, _month, _day.clamp(1, _daysInMonth))),
        ),
      ],
    );
  }
}

/// Type a few letters and pick a city from the built-in list.
class _PlaceSearch extends StatefulWidget {
  const _PlaceSearch();

  @override
  State<_PlaceSearch> createState() => _PlaceSearchState();
}

class _PlaceSearchState extends State<_PlaceSearch> {
  final TextEditingController _q = TextEditingController();
  List<Place> _results = const [];

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final typed = _q.text.trim();
    final exact =
        _results.any((p) => p.city.toLowerCase() == typed.toLowerCase());
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('place_search_field'),
          controller: _q,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          style: const TextStyle(fontSize: 15, color: AppPalette.textPrimary),
          onChanged: (v) => setState(() => _results = Places.search(v)),
          decoration: InputDecoration(
            hintText: 'Type your city, e.g. Delhi',
            counterText: '',
            isDense: true,
            filled: true,
            fillColor: AppPalette.card,
            prefixIcon: const Icon(Icons.location_on_outlined,
                size: 20, color: AppPalette.textMuted),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppPalette.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppPalette.blue, width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < _results.length; i++)
          _option(
            key: ValueKey('place_option_${_results[i].city}'),
            title: _results[i].city,
            subtitle: _results[i].subtitle,
            highlight: i == 0,
            onTap: () => Navigator.of(context).pop(_results[i]),
          ),
        if (typed.length >= 2 && !exact)
          _option(
            key: const ValueKey('place_use_typed'),
            title: 'Use "$typed"',
            subtitle: 'Not in the list',
            highlight: _results.isEmpty,
            onTap: () => Navigator.of(context).pop(Place(typed, '', '')),
          ),
        if (typed.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'Start typing to see places.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: AppPalette.textSecondary),
            ),
          ),
      ],
    );
  }

  Widget _option({
    required Key key,
    required String title,
    required String subtitle,
    required bool highlight,
    required VoidCallback onTap,
  }) {
    return Material(
      color: highlight ? AppPalette.blueTint : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.textPrimary)),
                Text(subtitle,
                    style: const TextStyle(
                        fontSize: 12, color: AppPalette.textSecondary)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
