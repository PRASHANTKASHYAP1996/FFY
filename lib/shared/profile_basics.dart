/// Lists and helpers for the Create profile step: gender, "I am a",
/// country, date of birth, age and zodiac.
class ProfileBasics {
  ProfileBasics._();

  /// Minimum age to use Friendify.
  static const int minimumAge = 18;

  /// Stored values match the Edit profile gender menu ('' = not shared).
  static const List<String> genders = <String>['Male', 'Female', 'Others'];
  static const String preferNotToSay = 'Prefer not to say';

  static const List<String> occupations = <String>[
    'Student',
    'Working',
    'Self-employed',
    'Homemaker',
    'Other',
  ];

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
