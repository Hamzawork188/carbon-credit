import 'package:drift/drift.dart';

QueryExecutor openLocalConnection() {
  throw UnsupportedError(
    'Local database connection is not supported on this platform.',
  );
}
