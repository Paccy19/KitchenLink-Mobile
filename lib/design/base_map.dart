import 'package:flutter/material.dart' hide Text;
import 'package:flutter_map/flutter_map.dart';

import '../core/config/app_config.dart';
import '../i18n/kl_text.dart';
import '../i18n/language.dart';

/// The base map every map in the app draws: CARTO's street map, or satellite
/// photos (Esri World Imagery) with CARTO's street and place names on top.
/// The choice is app-wide: switching on one map switches them all.
final ValueNotifier<bool> mapSatellite = ValueNotifier(false);

const _satelliteTiles = 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
const _labelTiles = 'https://basemaps.cartocdn.com/rastertiles/voyager_only_labels/{z}/{x}/{y}{r}.png';
const _package = 'com.kitchenlink.kitchenlink_mobile';

/// Put first in a FlutterMap's children, in place of a TileLayer.
class BaseMapTiles extends StatelessWidget {
  const BaseMapTiles({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: mapSatellite,
        builder: (context, satellite, _) => satellite
            ? Stack(children: [
                TileLayer(urlTemplate: _satelliteTiles, userAgentPackageName: _package, maxNativeZoom: 19),
                TileLayer(urlTemplate: _labelTiles, userAgentPackageName: _package, retinaMode: true),
              ])
            : TileLayer(urlTemplate: AppConfig.cartoTileUrl, userAgentPackageName: _package, retinaMode: true),
      );
}

/// The "Satellite" / "Map" button, in a corner of the map (put last in its children).
class MapStyleButton extends StatelessWidget {
  const MapStyleButton({super.key, this.alignment = Alignment.topLeft});

  final Alignment alignment;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: mapSatellite,
        builder: (context, satellite, _) => Align(
          alignment: alignment,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Material(
              color: Colors.white,
              elevation: 2,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => mapSatellite.value = !satellite,
                child: Tooltip(
                  message: tr(satellite ? 'Show the street map' : 'Show satellite photos'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(satellite ? Icons.map_outlined : Icons.satellite_alt_outlined, size: 16, color: const Color(0xFF3D1B0C)),
                      const SizedBox(width: 5),
                      Text(satellite ? 'Map' : 'Satellite', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF3D1B0C))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// The credits the two base maps require.
class BaseMapCredits extends StatelessWidget {
  const BaseMapCredits({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: mapSatellite,
        builder: (context, satellite, _) => Align(
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Text(
              satellite ? 'Imagery © Esri · © OpenStreetMap © CARTO' : '© OpenStreetMap © CARTO',
              style: TextStyle(fontSize: 9, color: satellite ? Colors.white70 : Colors.black54),
            ),
          ),
        ),
      );
}

/// The credit line for whichever base map is showing (Esri's when satellite is on).
class MapCreditsText extends StatelessWidget {
  const MapCreditsText({super.key, this.style});
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: mapSatellite,
        builder: (context, satellite, _) => Text(
          satellite ? 'Imagery © Esri · © OpenStreetMap © CARTO' : '© OpenStreetMap © CARTO',
          style: satellite ? (style ?? const TextStyle(fontSize: 9)).copyWith(color: Colors.white) : style,
        ),
      );
}
