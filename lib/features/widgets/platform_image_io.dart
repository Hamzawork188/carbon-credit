import 'dart:io';

import 'package:flutter/widgets.dart';

Widget buildPlatformImage(
  String path, {
  double? width,
  double? height,
  BoxFit fit = BoxFit.cover,
  Widget? fallback,
}) {
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return Image.network(
      path,
      width: width ?? double.infinity,
      height: height,
      fit: fit,
      errorBuilder: (_, _, _) => fallback ?? const SizedBox.shrink(),
    );
  }
  final file = File(path);
  if (file.existsSync()) {
    return Image.file(
      file,
      width: width ?? double.infinity,
      height: height,
      fit: fit,
    );
  }
  return fallback ?? const SizedBox.shrink();
}
