import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/domain_enums.dart';
import '../auth/sign_out_confirmation.dart';
import '../providers/app_providers.dart';
import '../widgets/password_field.dart';

/// Settings & About screen (Section 12, 13, 14).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _editSettingDialog(
    BuildContext context,
    WidgetRef ref, {
    required String settingKey,
    required String title,
    required String currentValue,
    required String actorId,
  }) async {
    final ctrl = TextEditingController(text: currentValue);
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Update $title'),
          content: TextField(
            controller: ctrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: title),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final val = ctrl.text.trim();
                if (val.isEmpty) return;
                await ref
                    .read(repositoryProvider)
                    .updateSetting(settingKey, val, actorId: actorId);
                ref.read(refreshCounterProvider.notifier).bump();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
    } finally {
      ctrl.dispose();
    }
  }

  Future<void> _changePasswordDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ChangePasswordDialog(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider);
    final themeMode = ref.watch(themeModeProvider);
    final session = ref.watch(sessionProvider).value;
    final paramsAsync = ref.watch(carbonParametersProvider);
    final user = session?.user;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.t('settings'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (user != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CircleAvatar(child: Icon(Icons.person)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.name,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${user.username.isNotEmpty ? "@${user.username} • " : ""}${user.emailOrPhone}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 6),
                          Chip(
                            label: Text(session!.role.label),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (user != null)
            Card(
              child: ListTile(
                leading: const Icon(Icons.lock_reset),
                title: const Text('Change Password'),
                subtitle: const Text('Update your sign-in password'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _changePasswordDialog(context, ref),
              ),
            ),
          Card(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.language),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.t('language'),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                Text(
                                  locale.languageCode == 'ur'
                                      ? l10n.t('urdu')
                                      : l10n.t('english'),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'en', label: Text('EN')),
                            ButtonSegment(value: 'ur', label: Text('اردو')),
                          ],
                          selected: {locale.languageCode},
                          onSelectionChanged: (selected) {
                            ref
                                .read(localeProvider.notifier)
                                .setLocale(Locale(selected.first));
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.brightness_6_outlined),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Appearance Mode',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                Text(
                                  themeMode == ThemeMode.dark
                                      ? 'Dark Mode'
                                      : (themeMode == ThemeMode.light
                                            ? 'Light Mode'
                                            : 'System Default'),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ThemeMode>(
                          segments: const [
                            ButtonSegment(
                              value: ThemeMode.system,
                              label: Text('Auto'),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              label: Text('Light'),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              label: Text('Dark'),
                            ),
                          ],
                          selected: {themeMode},
                          onSelectionChanged: (selected) {
                            ref
                                .read(themeModeProvider.notifier)
                                .setThemeMode(selected.first);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: Text(l10n.t('whyNotCertified')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/credits-info'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.sync),
                  title: Text(l10n.t('syncNow')),
                  subtitle: Text(
                    !ref.watch(syncServiceProvider).isConfigured
                        ? 'Offline local mode (Supabase .env not configured)'
                        : (ref.watch(syncServiceProvider).hasCloudSession
                              ? 'Supabase cloud session active'
                              : 'Supabase configured (sign in with Cloud Email/OTP to sync)'),
                  ),
                  onTap: () async {
                    final report = await ref
                        .read(syncServiceProvider)
                        .syncAll(societyId: session?.society?.id);
                    ref.read(refreshCounterProvider.notifier).bump();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(report.message ?? 'Done')),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
          paramsAsync.when(
            data: (params) => Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ListTile(
                    leading: Icon(Icons.tune),
                    title: Text('Model Parameters (Section 9.3)'),
                    subtitle: Text('Editable by Super Admin'),
                  ),
                  _ParamTile(
                    label: 'Root-to-shoot ratio',
                    value: params.rootShootRatio.toStringAsFixed(2),
                    canEdit: session?.role == UserRole.superAdmin,
                    onEdit: () => _editSettingDialog(
                      context,
                      ref,
                      settingKey: 'root_shoot_ratio',
                      title: 'Root-to-shoot ratio',
                      currentValue: params.rootShootRatio.toString(),
                      actorId: user?.id ?? 'super_admin',
                    ),
                  ),
                  _ParamTile(
                    label: 'Carbon fraction',
                    value: params.carbonFraction.toStringAsFixed(2),
                    canEdit: session?.role == UserRole.superAdmin,
                    onEdit: () => _editSettingDialog(
                      context,
                      ref,
                      settingKey: 'carbon_fraction',
                      title: 'Carbon fraction',
                      currentValue: params.carbonFraction.toString(),
                      actorId: user?.id ?? 'super_admin',
                    ),
                  ),
                  _ParamTile(
                    label: 'Uncertainty range (±%)',
                    value: '${params.uncertaintyPercent.toStringAsFixed(0)}%',
                    canEdit: session?.role == UserRole.superAdmin,
                    onEdit: () => _editSettingDialog(
                      context,
                      ref,
                      settingKey: 'uncertainty_percent',
                      title: 'Uncertainty (%)',
                      currentValue: params.uncertaintyPercent.toString(),
                      actorId: user?.id ?? 'super_admin',
                    ),
                  ),
                  _ParamTile(
                    label: 'Credit buffer (%)',
                    value: '${params.bufferPercent.toStringAsFixed(0)}%',
                    canEdit: session?.role == UserRole.superAdmin,
                    onEdit: () => _editSettingDialog(
                      context,
                      ref,
                      settingKey: 'buffer_percent',
                      title: 'Buffer (%)',
                      currentValue: params.bufferPercent.toString(),
                      actorId: user?.id ?? 'super_admin',
                    ),
                  ),
                  _ParamTile(
                    label: 'CO₂ conversion factor',
                    value: params.co2Factor.toStringAsFixed(4),
                    canEdit: false,
                    onEdit: () {},
                  ),
                  _ParamTile(
                    label: 'Formula version',
                    value: params.formulaVersion,
                    canEdit: false,
                    onEdit: () {},
                  ),
                ],
              ),
            ),
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.history),
                  title: const Text('Recent Audit Log'),
                  onTap: () async {
                    final logs = await ref
                        .read(repositoryProvider)
                        .getRecentAuditLogs(limit: 20);
                    if (!context.mounted) return;
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Audit Log'),
                        content: SizedBox(
                          width: double.maxFinite,
                          child: ListView(
                            shrinkWrap: true,
                            children: logs
                                .map(
                                  (l) => ListTile(
                                    dense: true,
                                    title: Text('${l.action} • ${l.entity}'),
                                    subtitle: Text(
                                      AppFormatters.dateTime(l.timestamp),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    Icons.delete_forever,
                    color: Colors.red.shade700,
                  ),
                  title: Text(
                    'Delete My Data & Account',
                    style: TextStyle(color: Colors.red.shade700),
                  ),
                  subtitle: const Text(
                    'Removes your profile, trees, and measurements',
                  ),
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Delete Personal Data?'),
                        content: const Text(
                          'This permanently deletes your local profile, trees, and measurement records.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red.shade700,
                            ),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Delete'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await ref.read(sessionProvider.notifier).deleteMyData();
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Sign Out'),
                  onTap: () => showSignOutConfirmation(context, ref),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'About & References\n'
            '• Chave et al. (2014), Global Change Biology\n'
            '• IPCC Guidelines for National GHG Inventories\n'
            '• Global Wood Density Database (Zanne et al.)\n'
            '• ${AppConstants.estimatedCreditLabel}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _ParamTile extends StatelessWidget {
  const _ParamTile({
    required this.label,
    required this.value,
    required this.canEdit,
    required this.onEdit,
  });

  final String label;
  final String value;
  final bool canEdit;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
          if (canEdit)
            IconButton(
              icon: const Icon(Icons.edit, size: 18),
              onPressed: onEdit,
            ),
        ],
      ),
    );
  }
}

/// Owns the change-password form controllers for the lifetime of the route.
class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog();

  @override
  ConsumerState<_ChangePasswordDialog> createState() =>
      _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _saving = false;
  String? _errorText;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_currentCtrl.text.isEmpty) {
      setState(() => _errorText = 'Enter your current password.');
      return;
    }
    if (_newCtrl.text.length < 8) {
      setState(
        () => _errorText = 'New password must be at least 8 characters.',
      );
      return;
    }
    if (_newCtrl.text != _confirmCtrl.text) {
      setState(() => _errorText = 'New passwords do not match.');
      return;
    }

    setState(() {
      _saving = true;
      _errorText = null;
    });
    final message = await ref
        .read(sessionProvider.notifier)
        .changePassword(
          currentPassword: _currentCtrl.text,
          newPassword: _newCtrl.text,
        );
    if (!mounted) return;
    if (message == null) {
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        const SnackBar(content: Text('Password updated.')),
      );
    } else {
      setState(() {
        _saving = false;
        _errorText = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Change Password'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PasswordField(
              controller: _currentCtrl,
              labelText: 'Current Password *',
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 10),
            PasswordField(
              controller: _newCtrl,
              labelText: 'New Password *',
              prefixIcon: const Icon(Icons.lock_reset),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 10),
            PasswordField(
              controller: _confirmCtrl,
              labelText: 'Confirm New Password *',
              prefixIcon: const Icon(Icons.check_circle_outline),
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) {
                if (!_saving) _submit();
              },
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorText!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Update Password'),
        ),
      ],
    );
  }
}
