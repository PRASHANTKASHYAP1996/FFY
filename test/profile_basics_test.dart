import 'package:flutter_test/flutter_test.dart';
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
}
