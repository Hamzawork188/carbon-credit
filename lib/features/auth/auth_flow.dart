import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Why the app is showing the email OTP screen.
enum EmailOtpPurpose {
  /// A brand-new account created with `auth.signUp`; the code is the Supabase
  /// "confirm signup" token.
  signup,

  /// A legacy account that was auto-confirmed before email confirmation was
  /// enabled. The code is an email login OTP sent with `signInWithOtp`.
  emailStepUp,
}

/// SharedPreferences key holding the email currently awaiting OTP.
const pendingEmailKey = 'pending_email_verification_email';

/// SharedPreferences key holding [EmailOtpPurpose] for the pending email.
const pendingEmailPurposeKey = 'pending_email_verification_purpose';

/// SharedPreferences key for the "must set a new password" recovery gate.
const passwordRecoveryPendingKey = 'password_recovery_pending';

/// SharedPreferences key holding the email of the pending password reset.
const passwordRecoveryEmailKey = 'password_recovery_email';

class EmailOtpFlow {
  const EmailOtpFlow({required this.email, required this.purpose});

  final String email;
  final EmailOtpPurpose purpose;
}

class EmailOtpFlowNotifier extends Notifier<EmailOtpFlow?> {
  @override
  EmailOtpFlow? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final email = prefs.getString(pendingEmailKey);
    if (email == null || email.trim().isEmpty) return;
    final rawPurpose = prefs.getString(pendingEmailPurposeKey);
    final purpose = rawPurpose == EmailOtpPurpose.signup.name
        ? EmailOtpPurpose.signup
        : EmailOtpPurpose.emailStepUp;
    state = EmailOtpFlow(email: email, purpose: purpose);
  }

  Future<void> start({
    required String email,
    required EmailOtpPurpose purpose,
  }) async {
    final normalized = email.trim().toLowerCase();
    state = EmailOtpFlow(email: normalized, purpose: purpose);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(pendingEmailKey, normalized);
    await prefs.setString(pendingEmailPurposeKey, purpose.name);
  }

  Future<void> clear() async {
    state = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(pendingEmailKey);
    await prefs.remove(pendingEmailPurposeKey);
  }
}

final emailOtpFlowProvider =
    NotifierProvider<EmailOtpFlowNotifier, EmailOtpFlow?>(
      EmailOtpFlowNotifier.new,
    );
