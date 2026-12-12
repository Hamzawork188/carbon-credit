import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../providers/app_providers.dart';
import 'auth_flow.dart';

/// Six-digit email verification screen used for:
///  * new signups ("Confirm signup" template), and
///  * legacy accounts that were auto-confirmed before email confirmation was
///    enabled (one-time step-up).
///
/// No app screen or data is reachable until this succeeds.
class EmailOtpScreen extends ConsumerStatefulWidget {
  const EmailOtpScreen({super.key});

  @override
  ConsumerState<EmailOtpScreen> createState() => _EmailOtpScreenState();
}

class _EmailOtpScreenState extends ConsumerState<EmailOtpScreen> {
  final _tokenController = TextEditingController();
  final _tokenFocus = FocusNode();

  bool _verifying = false;
  bool _resending = false;
  String? _error;
  String? _notice;
  Timer? _timer;
  int _secondsLeft = 60;

  @override
  void initState() {
    super.initState();
    _startCountdown();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _tokenFocus.requestFocus(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tokenController.dispose();
    _tokenFocus.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _secondsLeft = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() => _secondsLeft = 0);
      } else {
        setState(() => _secondsLeft -= 1);
      }
    });
  }

  Future<void> _verify(String email, EmailOtpPurpose purpose) async {
    final token = _tokenController.text.trim();
    if (token.length != 6) {
      setState(() => _error = 'Enter the 6-digit code from the email.');
      return;
    }
    if (_verifying) return;
    setState(() {
      _verifying = true;
      _error = null;
      _notice = null;
    });
    final outcome = await ref
        .read(sessionProvider.notifier)
        .verifyEmailOtp(email: email, token: token, purpose: purpose);
    if (!mounted) return;
    setState(() => _verifying = false);
    if (outcome.error != null) {
      setState(() => _error = outcome.error);
    }
    // On success the session state changes and the router moves on by itself.
  }

  Future<void> _resend(String email, EmailOtpPurpose purpose) async {
    if (_secondsLeft > 0 || _resending) return;
    setState(() {
      _resending = true;
      _error = null;
      _notice = null;
    });
    final error = await ref
        .read(sessionProvider.notifier)
        .resendEmailOtp(email: email, purpose: purpose);
    if (!mounted) return;
    setState(() {
      _resending = false;
      if (error != null) {
        _error = error;
      } else {
        _notice = 'A new 6-digit code was sent to $email.';
        _tokenController.clear();
        _startCountdown();
      }
    });
  }

  Future<void> _changeEmail() async {
    await ref.read(sessionProvider.notifier).signOut();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final email = session?.pendingEmailVerificationEmail;
    final purpose =
        session?.pendingEmailVerificationPurpose ?? EmailOtpPurpose.signup;

    if (email == null || email.isEmpty) {
      // Nothing pending: the router will normally have redirected already.
      return Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => context.go('/login'),
            child: const Text('Back to sign in'),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Verify your email'),
        actions: [
          TextButton.icon(
            onPressed: _verifying ? null : _changeEmail,
            icon: const Icon(Icons.logout, color: Colors.white),
            label: const Text(
              'Sign out',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.mark_email_unread_outlined,
                        size: 56,
                        color: AppTheme.accentOf(context),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Enter the 6-digit code',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        purpose == EmailOtpPurpose.signup
                            ? 'We emailed a confirmation code to $email. '
                                  'Your account is not active until you enter it.'
                            : 'For your security, confirm $email once more. '
                                  'We emailed a 6-digit code to this address.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey.shade700),
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: _tokenController,
                        focusNode: _tokenFocus,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        textAlign: TextAlign.center,
                        maxLength: 6,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        style: const TextStyle(
                          fontSize: 28,
                          letterSpacing: 10,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: const InputDecoration(
                          counterText: '',
                          hintText: '000000',
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _verify(email, purpose),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _verifying
                            ? null
                            : () => _verify(email, purpose),
                        child: _verifying
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Verify and continue'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: (_resending || _secondsLeft > 0)
                            ? null
                            : () => _resend(email, purpose),
                        child: Text(
                          _resending
                              ? 'Sending…'
                              : _secondsLeft > 0
                              ? 'Resend code in ${_secondsLeft}s'
                              : 'Resend code',
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _verifying ? null : _changeEmail,
                        child: const Text('Use a different email address'),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ] else if (_notice != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _notice!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppTheme.leafSecondary),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        'Did not get the email? Check the spam/junk folder and '
                        'make sure the address is correct. Codes expire after a '
                        'short time.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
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
  }
}
