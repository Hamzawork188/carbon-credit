import 'package:flutter/widgets.dart';

Widget buildPlatformImage(
  String path, {
  double? height,
  BoxFit fit = BoxFit.cover,
  Widget? fallback,
}) {
  if (path.startsWith('blob:') ||
      path.startsWith('data:') ||
      path.startsWith('http://') ||
      path.startsWith('https://')) {
    return Image.network(
      path,
      height: height,
      width: double.infinity,
      fit: fit,
      errorBuilder: (_, _, _) => fallback ?? const SizedBox.shrink(),
    );
  }
  return fallback ?? const SizedBox.shrink();
}
