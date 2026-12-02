import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:surplus_share/core/config/app_map_config.dart';
import 'package:surplus_share/core/theme/app_tokens.dart';

/// Shared bordered Material 3 map container wrapping [FlutterMap] and the
/// standard OpenStreetMap [TileLayer] so map chrome stays DRY across screens.
class AppMapContainer extends StatelessWidget {
  const new({
    required this.height,
    required this.options,
    required this.layers,
    this.mapController,
    this.enableNetworkTiles = true,
    this.overlay,
    super.key,
  });

  final double height;
  final MapOptions options;
  final List<Widget> layers;
  final MapController? mapController;
  final bool enableNetworkTiles;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final map = FlutterMap(
      mapController: mapController,
      options: options,
      children: [
        if (enableNetworkTiles)
          TileLayer(
            urlTemplate: AppMapConfig.tileUrlTemplate,
            userAgentPackageName: AppMapConfig.userAgentPackageName,
          ),
        ...layers,
      ],
    );

    return ClipRRect(
      borderRadius: AppRadius.circular(AppRadius.lg),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.7),
          ),
          borderRadius: AppRadius.circular(AppRadius.lg),
        ),
        child: SizedBox(
          height: height,
          child: overlay == null ? map : Stack(children: [map, overlay!]),
        ),
      ),
    );
  }
}
