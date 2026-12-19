import 'package:flutter/widgets.dart';

Widget buildPlatformImage(
  String path, {
  double? width,
  double? height,
  BoxFit fit = BoxFit.cover,
  Widget? fallback,
}) {
  return fallback ?? const SizedBox.shrink();
}
