import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../widgets/password_field.dart';

enum _ResetStep { email, otp, password }

/// Forgot-password flow:
///   email -> 6-digit recovery code -> new password -> sign out -> login.
///
/// The recovery session is gated in [SessionState]; the dashboard cannot be
/// reached until the password has actually been changed.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _emailController = TextEditingController();
  final _tokenController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  _ResetStep _step = _ResetStep.email;
  String? _email;
  String? _error;
  String? _notice;
  bool _busy = false;
  Timer? _timer;
  int _secondsLeft = 60;

  @override
  void initState() {
    super.initState();
    _loadGate();
  }

  void _loadGate() {
    final session = ref.read(sessionProvider).value;
    if (session?.passwordRecoveryRequired == true) {
      _step = _ResetStep.password;
      _email = session?.passwordRecoveryEmail;
      _notice = 'Code accepted. Set your new password to finish.';
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _emailController.dispose();
    _tokenController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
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

  Future<void> _sendCode() async {
    if (_busy) return;
    final email = _emailController.text.trim().toLowerCase();
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    // Always returns null for a valid address, so this screen cannot be used
    // to discover whether an email is registered.
    final error = await ref
        .read(sessionProvider.notifier)
        .requestPasswordReset(email);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _email = email;
      _step = _ResetStep.otp;
      _notice =
          'If this address is registered, a 6-digit reset code is on '
          'its way. Check the spam/junk folder too.';
      if (error != null) _error = error;
    });
    _startCountdown();
  }

  Future<void> _verifyCode() async {
    if (_busy) return;
    final token = _tokenController.text.trim();
    if (token.length != 6) {
      setState(() => _error = 'Enter the 6-digit code from the email.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    final error = await ref
        .read(sessionProvider.notifier)
        .verifyRecoveryOtp(email: _email ?? '', token: token);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error != null) {
        _error = error;
      } else {
        _step = _ResetStep.password;
        _notice = 'Code accepted. Choose a new password.';
      }
    });
  }

  Future<void> _savePassword() async {
    if (_busy) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await ref
        .read(sessionProvider.notifier)
        .updateRecoveredPassword(_passwordController.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Password updated. Sign in with your new password.'),
      ),
    );
    context.go('/login');
  }

  Future<void> _cancel() async {
    await ref.read(sessionProvider.notifier).signOut();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    // Keep the gate in sync if the session loads after this screen mounts.
    ref.listen(sessionProvider, (previous, next) {
      final session = next.value;
      if (session?.passwordRecoveryRequired == true &&
          _step != _ResetStep.password) {
        setState(() {
          _step = _ResetStep.password;
          _email = session?.passwordRecoveryEmail ?? _email;
          _notice = 'Code accepted. Set your new password to finish.';
        });
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reset password'),
        actions: [
          TextButton(
            onPressed: _busy ? null : _cancel,
            child: const Text('Cancel', style: TextStyle(color: Colors.white)),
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
                        Icons.lock_reset,
                        size: 56,
                        color: AppTheme.accentOf(context),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        switch (_step) {
                          _ResetStep.email => 'Forgot your password?',
                          _ResetStep.otp => 'Enter the reset code',
                          _ResetStep.password => 'Set a new password',
                        },
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        switch (_step) {
                          _ResetStep.email =>
                            'Enter the email address on your account and we '
                                'will send a 6-digit reset code.',
                          _ResetStep.otp =>
                            'Enter the 6-digit code sent to ${_email ?? 'your email'}.',
                          _ResetStep.password =>
                            'You are signed in for recovery only. The rest of '
                                'the app stays locked until you set a new password.',
                        },
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey.shade700),
                      ),
                      const SizedBox(height: 20),
                      if (_step == _ResetStep.email) ..._buildEmailStep(),
                      if (_step == _ResetStep.otp) ..._buildOtpStep(),
                      if (_step == _ResetStep.password) ..._buildPasswordStep(),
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
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: _busy ? null : _cancel,
                        child: const Text('Back to sign in'),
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

  List<Widget> _buildEmailStep() => [
    TextField(
      controller: _emailController,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.done,
      decoration: const InputDecoration(
        labelText: 'Email address',
        prefixIcon: Icon(Icons.alternate_email),
      ),
      onSubmitted: (_) => _sendCode(),
    ),
    const SizedBox(height: 16),
    ElevatedButton(
      onPressed: _busy ? null : _sendCode,
      child: _busy
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('Send reset code'),
    ),
  ];

  List<Widget> _buildOtpStep() => [
    TextField(
      controller: _tokenController,
      keyboardType: TextInputType.number,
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
      decoration: const InputDecoration(counterText: '', hintText: '000000'),
      onSubmitted: (_) => _verifyCode(),
    ),
    const SizedBox(height: 16),
    ElevatedButton(
      onPressed: _busy ? null : _verifyCode,
      child: _busy
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('Verify code'),
    ),
    const SizedBox(height: 8),
    OutlinedButton(
      onPressed: (_busy || _secondsLeft > 0) ? null : () => _resendCode(),
      child: Text(
        _secondsLeft > 0 ? 'Resend code in ${_secondsLeft}s' : 'Resend code',
      ),
    ),
    TextButton(
      onPressed: _busy
          ? null
          : () => setState(() {
              _step = _ResetStep.email;
              _error = null;
              _notice = null;
              _tokenController.clear();
            }),
      child: const Text('Use a different email'),
    ),
  ];

  Future<void> _resendCode() async {
    final email = _email;
    if (email == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    await ref.read(sessionProvider.notifier).requestPasswordReset(email);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _notice = 'If this address is registered, a new code was sent.';
      _tokenController.clear();
    });
    _startCountdown();
  }

  List<Widget> _buildPasswordStep() => [
    Form(
      key: _formKey,
      child: Column(
        children: [
          PasswordField(
            controller: _passwordController,
            labelText: 'New password',
            validator: (v) {
              if (v == null || v.length < 8) {
                return 'Use at least 8 characters';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          PasswordField(
            controller: _confirmController,
            labelText: 'Confirm new password',
            textInputAction: TextInputAction.done,
            validator: (v) {
              if (v != _passwordController.text) {
                return 'Passwords do not match';
              }
              return null;
            },
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    ElevatedButton(
      onPressed: _busy ? null : _savePassword,
      child: _busy
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('Save password and sign in'),
    ),
  ];
}
