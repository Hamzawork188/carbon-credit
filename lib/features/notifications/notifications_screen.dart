import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../providers/app_providers.dart';

/// Notifications center showing tree request updates, campaigns, complaints, and marketplace events.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notificationsAsync = ref.watch(notificationsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            tooltip: 'Mark all read',
            icon: const Icon(Icons.done_all),
            onPressed: () async {
              final uid = ref.read(sessionProvider).value?.user?.id;
              if (uid == null) return;
              await ref.read(repositoryProvider).markAllNotificationsRead(uid);
              try {
                final sid = ref.read(sessionProvider).value?.society?.id;
                await ref.read(syncServiceProvider).syncAll(societyId: sid);
              } catch (_) {}
              ref.read(refreshCounterProvider.notifier).bump();
            },
          ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: () async {
              final sid = ref.read(sessionProvider).value?.society?.id;
              try {
                await ref.read(syncServiceProvider).syncAll(societyId: sid);
              } catch (_) {}
              ref.read(refreshCounterProvider.notifier).bump();
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: notificationsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading notifications: $e')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.notifications_none, size: 56, color: Colors.grey),
                    SizedBox(height: 12),
                    Text('No notifications yet.'),
                    SizedBox(height: 6),
                    Text(
                      'Updates on tree verifications, campaigns, complaints, and credit sales appear here.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: item.isRead
                        ? Colors.grey.shade300
                        : Theme.of(context).colorScheme.primaryContainer,
                    child: Icon(
                      _iconForCategory(item.category),
                      color: item.isRead
                          ? Colors.grey.shade700
                          : Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  title: Text(
                    item.title,
                    style: TextStyle(
                      fontWeight:
                          item.isRead ? FontWeight.normal : FontWeight.bold,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(item.body),
                      const SizedBox(height: 4),
                      Text(
                        AppFormatters.dateTime(item.createdAt),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  trailing: item.isRead
                      ? const Icon(Icons.done, size: 18, color: Colors.green)
                      : TextButton(
                          onPressed: () async {
                            await ref
                                .read(repositoryProvider)
                                .markNotificationRead(item.id);
                            ref.read(refreshCounterProvider.notifier).bump();
                          },
                          child: const Text('Mark Read'),
                        ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  IconData _iconForCategory(String category) {
    return switch (category) {
      'tree_request' => Icons.verified_outlined,
      'campaign' => Icons.park_outlined,
      'complaint' => Icons.report_problem_outlined,
      'marketplace' => Icons.storefront_outlined,
      'project_verification' => Icons.workspace_premium_outlined,
      _ => Icons.notifications_outlined,
    };
  }
}
