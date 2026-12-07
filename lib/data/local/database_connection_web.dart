import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

QueryExecutor openLocalConnection() {
  return LazyDatabase(() async {
    final result = await WasmDatabase.open(
      databaseName: 'tree_carbon_capture',
      sqlite3Uri: Uri.parse('sqlite3.wasm'),
      driftWorkerUri: Uri.parse('drift_worker.js'),
    );
    return result.resolvedExecutor;
  });
}
