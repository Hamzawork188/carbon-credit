import 'dart:async';

import 'package:flutter/widgets.dart';

import 'supabase_sync_service.dart';

/// Keeps the local cache fresh while the app is open.
///
/// Listens to Supabase Realtime (through [SupabaseSyncService]), debounces
/// bursts of change events into a single pull, and refreshes when the app
/// returns to the foreground. Every completed pull calls [onChanged] so the
/// Riverpod data providers re-query the local database.
class RealtimeSyncController with WidgetsBindingObserver {
  RealtimeSyncController({required this.sync, required this.onChanged}) {
    WidgetsBinding.instance.addObserver(this);
  }

  final SupabaseSyncService sync;
  final VoidCallback onChanged;

  Timer? _debounce;
  String? _sessionKey;
  String? _societyId;
  bool _syncing = false;
  bool _syncAgain = false;
  bool _disposed = false;

  bool get isSubscribed => sync.realtimeKey != null;

  Future<void> updateSession({
    required bool authenticated,
    String? userId,
    String? societyId,
    bool initialSyncComplete = false,
  }) async {
    if (_disposed) return;
    if (!authenticated || userId == null) {
      _sessionKey = null;
      _societyId = null;
      await sync.unsubscribeFromChanges();
      return;
    }
    final key = '$userId:${societyId ?? '-'}';
    final changed = key != _sessionKey;
    _sessionKey = key;
    // Never keep a previous account/society scope when the scope changes.
    if (changed) _societyId = societyId;
    await sync.subscribeToChanges(
      societyId: societyId,
      userId: userId,
      onChange: (_) => _scheduleSync(),
    );
    // New login / role switch / society change: pull once immediately.
    if (changed && !initialSyncComplete) _scheduleSync(immediate: true);
  }

  void _scheduleSync({bool immediate = false}) {
    if (_disposed) return;
    _debounce?.cancel();
    _debounce = Timer(
      Duration(milliseconds: immediate ? 0 : 600),
      () => unawaited(syncNow()),
    );
  }

  /// Pulls the latest cloud rows and refreshes every listening screen.
  Future<void> syncNow() async {
    if (_disposed) return;
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    _syncing = true;
    try {
      final result = await sync.syncAll(societyId: _societyId);
      // Only refresh screens when rows actually moved — an unconditional
      // bump made every login flash a full reload even with nothing new.
      if (!_disposed &&
          result.pushedCount + result.pulledCount + result.failedCount > 0) {
        onChanged();
      }
    } catch (e) {
      debugPrint('[realtime] sync failed: $e');
    } finally {
      _syncing = false;
      if (_syncAgain && !_disposed) {
        _syncAgain = false;
        _scheduleSync();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _scheduleSync(immediate: true);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _debounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    await sync.unsubscribeFromChanges();
  }
}
