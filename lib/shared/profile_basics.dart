import 'models/app_user_model.dart';

/// Lists and helpers for the Create profile step: gender, "I am a",
/// country, date of birth, age and zodiac.
/// "28 yrs · Leo · Working professional · New Delhi, India" for a profile.
String profileDetailsLine(AppUserModel u) => ProfileBasics.profileLine(
      birthDate: u.birthDate,
      age: u.publicAge,
      zodiac: u.zodiac,
      occupation: u.occupation,
      city: u.city,
      country: u.country,
    );

class ProfileBasics {
  ProfileBasics._();

  /// Minimum age to use Friendify.
  static const int minimumAge = 18;

  /// Stored values match the Edit profile gender menu ('' = not shared).
  static const List<String> genders = <String>['Male', 'Female', 'Others'];
  static const String preferNotToSay = 'Prefer not to say';

  /// "I am a" categories, shown as tiles.
  static const List<String> occupations = <String>[
    'Student',
    'Working professional',
    'Business owner',
    'Freelancer',
    'Healthcare',
    'Teacher',
    'Creative / Artist',
    'Government job',
    'Homemaker',
    'Looking for work',
    'Retired',
    'Other',
  ];

  /// The 12 signs in calendar order with their date ranges.
  static const List<String> zodiacSigns = <String>[
    'Aries',
    'Taurus',
    'Gemini',
    'Cancer',
    'Leo',
    'Virgo',
    'Libra',
    'Scorpio',
    'Sagittarius',
    'Capricorn',
    'Aquarius',
    'Pisces',
  ];

  static const List<String> zodiacRanges = <String>[
    'Mar 21 - Apr 19',
    'Apr 20 - May 20',
    'May 21 - Jun 20',
    'Jun 21 - Jul 22',
    'Jul 23 - Aug 22',
    'Aug 23 - Sep 22',
    'Sep 23 - Oct 22',
    'Oct 23 - Nov 21',
    'Nov 22 - Dec 21',
    'Dec 22 - Jan 19',
    'Jan 20 - Feb 18',
    'Feb 19 - Mar 20',
  ];

  static const List<String> months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// Shown as "14 Aug 1998".
  static String showDateShort(DateTime d) =>
      '${d.day} ${months[d.month - 1]} ${d.year}';

  /// "28 yrs · Leo · Working professional · New Delhi, India" for profiles.
  /// Empty parts are left out.
  static String profileLine({
    String birthDate = '',
    int? age,
    required String zodiac,
    required String occupation,
    required String city,
    required String country,
    DateTime? today,
  }) {
    final parts = <String>[];
    final dob = parseStored(birthDate);
    final years = dob != null ? ageOn(dob, today ?? DateTime.now()) : age;
    if (years != null && years >= minimumAge) parts.add('$years yrs');
    if (zodiac.trim().isNotEmpty) parts.add(zodiac.trim());
    if (occupation.trim().isNotEmpty) parts.add(occupation.trim());
    final place = [city.trim(), country.trim()].where((e) => e.isNotEmpty);
    if (place.isNotEmpty) parts.add(place.join(', '));
    return parts.join(' \u00B7 ');
  }

  static const String defaultCountry = 'India';

  static const List<String> countries = <String>[
    'India',
    'Bangladesh',
    'Nepal',
    'Sri Lanka',
    'Pakistan',
    'United Arab Emirates',
    'Saudi Arabia',
    'Qatar',
    'Kuwait',
    'Oman',
    'Singapore',
    'Malaysia',
    'United Kingdom',
    'United States',
    'Canada',
    'Australia',
    'New Zealand',
    'Germany',
    'Other',
  ];

  /// Whole years between [birthDate] and [today].
  static int ageOn(DateTime birthDate, DateTime today) {
    var age = today.year - birthDate.year;
    final hadBirthday = today.month > birthDate.month ||
        (today.month == birthDate.month && today.day >= birthDate.day);
    if (!hadBirthday) age -= 1;
    return age;
  }

  /// Western zodiac sign for a date of birth.
  static String zodiacFor(DateTime d) {
    final md = d.month * 100 + d.day;
    if (md >= 321 && md <= 419) return 'Aries';
    if (md >= 420 && md <= 520) return 'Taurus';
    if (md >= 521 && md <= 620) return 'Gemini';
    if (md >= 621 && md <= 722) return 'Cancer';
    if (md >= 723 && md <= 822) return 'Leo';
    if (md >= 823 && md <= 922) return 'Virgo';
    if (md >= 923 && md <= 1022) return 'Libra';
    if (md >= 1023 && md <= 1121) return 'Scorpio';
    if (md >= 1122 && md <= 1221) return 'Sagittarius';
    if (md >= 1222 || md <= 119) return 'Capricorn';
    if (md >= 120 && md <= 218) return 'Aquarius';
    return 'Pisces';
  }

  /// Stored as YYYY-MM-DD.
  static String storeDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Shown as DD / MM / YYYY.
  static String showDate(DateTime d) => '${d.day.toString().padLeft(2, '0')} / '
      '${d.month.toString().padLeft(2, '0')} / ${d.year}';

  static DateTime? parseStored(String value) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value.trim());
    if (m == null) return null;
    return DateTime(
        int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  }
}
