import 'package:carbon_credit/data/local/app_database.dart';
import 'package:carbon_credit/data/sync/realtime_sync_controller.dart';
import 'package:carbon_credit/data/sync/supabase_sync_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _RealtimeSyncService extends SupabaseSyncService {
  _RealtimeSyncService({required super.db});

  void Function(String table)? listener;
  int syncCount = 0;

  @override
  Future<void> subscribeToChanges({
    required String? societyId,
    required String? userId,
    required void Function(String table) onChange,
  }) async {
    listener = onChange;
  }

  @override
  Future<SyncReport> syncAll({String? societyId}) async {
    syncCount++;
    return const SyncReport(pushedCount: 0, pulledCount: 1, isOnline: true);
  }

  @override
  Future<void> unsubscribeFromChanges() async {
    listener = null;
  }
}

void main() {
  testWidgets('tree request realtime updates refresh the resident session', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    final sync = _RealtimeSyncService(db: database);
    var refreshCount = 0;
    final controller = RealtimeSyncController(
      sync: sync,
      onChanged: () => refreshCount++,
    );
    addTearDown(() async {
      await controller.dispose();
      await database.close();
    });

    await controller.updateSession(
      authenticated: true,
      userId: 'resident-user',
      societyId: 'resident-society',
      initialSyncComplete: true,
    );
    sync.listener!('tree_requests');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    expect(sync.syncCount, 1);
    expect(refreshCount, 1);
  });
}
