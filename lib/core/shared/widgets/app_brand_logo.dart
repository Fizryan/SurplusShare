import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';

/// Single Source of Truth widget for the Surplus Share brand logo asset.
class AppBrandLogo extends StatelessWidget {
  const new({this.size = 36, this.borderRadius, super.key});

  static const String assetPath =
      'assets/images/surplus-share-icon_512x512.png';

  final double size;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final radius = borderRadius ?? (size * 0.25).clamp(6, AppRadius.lg);
    final pixelSize = (size * MediaQuery.devicePixelRatioOf(context)).round();

    return ClipRRect(
      borderRadius: AppRadius.circular(radius),
      child: Image.asset(
        assetPath,
        width: size,
        height: size,
        cacheWidth: pixelSize > 0 ? pixelSize : null,
        fit: BoxFit.cover,
        semanticLabel: 'Logo Surplus Share',
        errorBuilder: (_, _, _) => Container(
          width: size,
          height: size,
          color: colorScheme.primaryContainer,
          alignment: Alignment.center,
          child: Icon(
            Icons.eco_rounded,
            size: size * 0.55,
            color: colorScheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}
