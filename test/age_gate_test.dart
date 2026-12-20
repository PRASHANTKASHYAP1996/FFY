import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/screens/age_gate_screen.dart';
import 'package:friendify/shared/models/app_user_model.dart';
import 'package:friendify/shared/profile_basics.dart';

AppUserModel _user(String birthDate) => AppUserModel.fromMap(
    <String, dynamic>{'uid': 'u1', 'birthDate': birthDate});

void main() {
  test('missing or broken date of birth needs the age screen', () {
    expect(hasStoredBirthDate(_user('')), isFalse);
    expect(hasStoredBirthDate(_user('not a date')), isFalse);
    expect(hasStoredBirthDate(_user('1998-08-14')), isTrue);
  });

  test('under 18 is caught, 18 and over is let in', () {
    final now = DateTime.now();
    final seventeen = DateTime(now.year - 17, now.month, now.day);
    final eighteen = DateTime(now.year - 18, now.month, now.day);
    expect(isStoredUnderAge(_user(ProfileBasics.storeDate(seventeen))), isTrue);
    expect(isStoredUnderAge(_user(ProfileBasics.storeDate(eighteen))), isFalse);
    expect(isStoredUnderAge(_user('')), isFalse);
  });
}
