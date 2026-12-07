import 'package:zaino/shared/widgets/platform_ui/platform_ui.dart';

/// Whether Zaino can rely on native iOS Liquid Glass rendering.
bool zainoSupportsNativeGlass({bool? isIOS, int? iosMajorVersion}) {
  if (isIOS == null && iosMajorVersion == null) {
    return PlatformUiCapabilities.usesNativeIOS26;
  }
  final effectiveIsIOS = isIOS ?? PlatformInfo.isIOS;
  if (!effectiveIsIOS) {
    return false;
  }

  final effectiveIosVersion = iosMajorVersion ?? PlatformInfo.iOSVersion;
  return effectiveIosVersion >= 26;
}

/// Whether glass-styled chrome should use Zaino's opaque fallback treatment.
bool zainoUsesOpaqueGlassFallback({
  bool? isAndroid,
  bool? isIOS,
  int? iosMajorVersion,
}) {
  if (isAndroid ?? PlatformInfo.isAndroid) {
    return true;
  }

  final effectiveIsIOS = isIOS ?? PlatformInfo.isIOS;
  return effectiveIsIOS &&
      !zainoSupportsNativeGlass(
        isIOS: effectiveIsIOS,
        iosMajorVersion: iosMajorVersion,
      );
}
