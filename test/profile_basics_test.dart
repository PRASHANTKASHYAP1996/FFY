import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/shared/places.dart';
import 'package:friendify/shared/profile_basics.dart';

void main() {
  test('zodiac edges', () {
    expect(ProfileBasics.zodiacFor(DateTime(1998, 8, 14)), 'Leo');
    expect(ProfileBasics.zodiacFor(DateTime(2000, 3, 21)), 'Aries');
    expect(ProfileBasics.zodiacFor(DateTime(2000, 3, 20)), 'Pisces');
    expect(ProfileBasics.zodiacFor(DateTime(2000, 12, 22)), 'Capricorn');
    expect(ProfileBasics.zodiacFor(DateTime(2000, 1, 19)), 'Capricorn');
    expect(ProfileBasics.zodiacFor(DateTime(2000, 1, 20)), 'Aquarius');
    expect(ProfileBasics.zodiacFor(DateTime(2000, 2, 29)), 'Pisces');
  });

  test('age counts the birthday', () {
    final today = DateTime(2026, 12, 19);
    expect(ProfileBasics.ageOn(DateTime(2008, 12, 19), today), 18);
    expect(ProfileBasics.ageOn(DateTime(2008, 12, 20), today), 17);
    expect(ProfileBasics.ageOn(DateTime(1998, 8, 14), today), 28);
  });

  test('stored date round trip', () {
    final d = DateTime(1998, 8, 4);
    expect(ProfileBasics.storeDate(d), '1998-08-04');
    expect(ProfileBasics.parseStored('1998-08-04'), d);
    expect(ProfileBasics.parseStored(''), isNull);
    expect(ProfileBasics.showDate(d), '04 / 08 / 1998');
  });

  test('place search finds New Delhi first for "de"', () {
    final r = Places.search('de');
    expect(r.first.city, 'New Delhi');
    expect(r.first.label, 'New Delhi, Delhi, India');
  });

  test('profile line shows age, zodiac, job and place', () {
    expect(
      ProfileBasics.profileLine(
        birthDate: '1998-08-14',
        zodiac: 'Leo',
        occupation: 'Working professional',
        city: 'New Delhi',
        country: 'India',
        today: DateTime(2026, 12, 19),
      ),
      '28 yrs \u00B7 Leo \u00B7 Working professional \u00B7 New Delhi, India',
    );
    expect(
        ProfileBasics.profileLine(
            age: 30, zodiac: '', occupation: '', city: '', country: ''),
        '30 yrs');
  });
}
