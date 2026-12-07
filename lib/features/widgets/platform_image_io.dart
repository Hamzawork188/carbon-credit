import 'dart:io';

import 'package:flutter/widgets.dart';

Widget buildPlatformImage(
  String path, {
  double? height,
  BoxFit fit = BoxFit.cover,
  Widget? fallback,
}) {
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return Image.network(
      path,
      height: height,
      width: double.infinity,
      fit: fit,
      errorBuilder: (_, _, _) => fallback ?? const SizedBox.shrink(),
    );
  }
  final file = File(path);
  if (file.existsSync()) {
    return Image.file(
      file,
      height: height,
      width: double.infinity,
      fit: fit,
    );
  }
  return fallback ?? const SizedBox.shrink();
}
