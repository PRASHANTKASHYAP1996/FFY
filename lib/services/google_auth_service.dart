import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../repositories/user_repository.dart';
import '../screens/quick_setup_screen.dart';

/// "Continue with Google": Android account picker, then Firebase sign in.
/// A brand-new account is sent through Quick setup like an email sign up.
class GoogleAuthService {
  GoogleAuthService._();

  static Future<void>? _init;

  static Future<void> _ensureInitialized() {
    return _init ??= GoogleSignIn.instance.initialize();
  }

  /// Returns false when the person closes the account picker.
  static Future<bool> signIn() async {
    await _ensureInitialized();

    final GoogleSignInAccount account;
    try {
      account = await GoogleSignIn.instance.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return false;
      }
      rethrow;
    }

    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw Exception('Google sign-in failed. Please try again.');
    }

    final result = await FirebaseAuth.instance.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
    if (result.additionalUserInfo?.isNewUser == true) {
      await QuickSetupScreen.markPending();
    }

    final user = result.user;
    if (user != null) {
      var name = (user.displayName ?? account.displayName ?? '').trim();
      if (name.length > 40) name = name.substring(0, 40).trim();
      await UserRepository.instance.ensureProfile(
        email: user.email?.trim() ?? account.email,
        displayName: name.isEmpty ? null : name,
      );
    }
    return true;
  }

  /// Forget the chosen Google account so the picker shows next time.
  static Future<void> signOut() async {
    try {
      await _ensureInitialized();
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Not signed in with Google; nothing to forget.
    }
  }
}
