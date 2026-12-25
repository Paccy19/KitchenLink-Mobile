import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_client.dart';
import '../../design/base_map.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import '../client_theme.dart';
import '../taxi_api.dart';
import '../widgets/market_ui.dart';

/// The token in a shared ride's link (`https://…/taxi/shared/<token>`).
String? sharedRideTokenFromUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return null;
  final parts = uri.pathSegments;
  final at = parts.indexOf('shared');
  if (at < 1 || parts[at - 1] != 'taxi' || at + 1 >= parts.length || parts[at + 1].isEmpty) return null;
  return parts[at + 1];
}

/// A ride shared with you (the website's TaxiSharedPage, a public link a
/// passenger sends to someone they trust): who drives, which car, where it
/// is now and where it is going, refreshed every 15 s. No sign-in needed.
class TaxiSharedScreen extends StatefulWidget {
  const TaxiSharedScreen({super.key, required this.token});
  final String token;

  @override
  State<TaxiSharedScreen> createState() => _TaxiSharedScreenState();
}

class _TaxiSharedScreenState extends State<TaxiSharedScreen> {
  Json? _ride;
  String? _error;
  Timer? _timer;
  final _map = MapController();
  bool _ready = false;
  String _fitted = '';

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final ride = await context.read<TaxiApi>().shared(widget.token);
      if (!mounted) return;
      setState(() {
        _ride = ride;
        _error = null;
      });
      _fit();
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'This ride is not shared any more.');
    }
  }

  Map<String, dynamic> _m(Object? v) => v is Map ? v.cast<String, dynamic>() : const {};

  List<LatLng> get _route => [
        for (final p in (_ride?['route'] is List ? _ride!['route'] as List : const []))
          if (p is List && p.length >= 2 && p[0] is num && p[1] is num) LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble()),
      ];

  LatLng? _point(Object? raw) {
    final m = _m(raw);
    return m['latitude'] is num && m['longitude'] is num ? LatLng((m['latitude'] as num).toDouble(), (m['longitude'] as num).toDouble()) : null;
  }

  void _fit() {
    final car = _point(_ride?['driver_location']);
    final key = '${_m(_ride?['driver_location'])['at']}';
    if (!_ready || key == _fitted) return;
    final points = [..._route, ?car, ?_point(_ride?['dropoff'])];
    if (points.isEmpty) return;
    _fitted = key;
    if (points.length == 1) {
      _map.move(points.first, 14);
    } else {
      _map.fitCamera(CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.all(40)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ride = _ride;
    return MarketPage(
      title: 'A ride shared with you',
      body: _error != null && ride == null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: kText(16, weight: FontWeight.w900))))
          : ride == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                  Panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      StatusPill('${ride['status_label'] ?? ''}', background: K.stone100, foreground: K.brown700),
                      const SizedBox(height: 8),
                      () {
                        final v = _m(ride['vehicle']);
                        final car = [v['colour'], v['make'], v['model']].where((x) => x != null && '$x'.isNotEmpty).join(' ');
                        return Row(children: [
                          Icon(Icons.directions_car_filled_outlined, color: K.brown500),
                          const SizedBox(width: 8),
                          Expanded(child: Text('$car${'${v['plate_number'] ?? ''}'.isNotEmpty ? ' · ${v['plate_number']}' : ''}', style: kText(15, weight: FontWeight.w900))),
                        ]);
                      }(),
                      const SizedBox(height: 6),
                      Row(children: [
                        Text('${tr('Driver')}: ${_m(ride['driver'])['name'] ?? ''}', style: kText(13, color: K.stone600)),
                        if (_m(ride['driver'])['verified'] == true) ...[const SizedBox(width: 4), Icon(Icons.verified, size: 16, color: Colors.green.shade600, semanticLabel: trn('Verified'))],
                      ]),
                      if ('${_m(ride['dropoff'])['label'] ?? ''}'.isNotEmpty) Text('${tr('Going to')}: ${_m(ride['dropoff'])['label']}', style: kText(13, color: K.stone600)),
                      if (_m(ride['driver_location'])['at'] != null)
                        Text(
                          '${tr('Position updated')} ${TimeOfDay.fromDateTime(DateTime.parse('${_m(ride['driver_location'])['at']}').toLocal()).format(context)}',
                          style: kText(11.5, color: K.stone500),
                        ),
                      const SizedBox(height: 6),
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: K.red500, padding: EdgeInsets.zero),
                        onPressed: () => launchUrl(Uri(scheme: 'tel', path: '112')),
                        icon: const Icon(Icons.phone, size: 18),
                        label: const Text('Emergency: call 112'),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: SizedBox(
                      height: 380,
                      child: FlutterMap(
                        mapController: _map,
                        options: MapOptions(
                          initialCenter: _point(ride['driver_location']) ?? _point(ride['dropoff']) ?? (_route.isNotEmpty ? _route.first : const LatLng(-1.9441, 30.0619)),
                          initialZoom: 13,
                          onMapReady: () {
                            _ready = true;
                            _fit();
                          },
                        ),
                        children: [
                          const BaseMapTiles(),
                          if (_route.length > 1) PolylineLayer(polylines: [Polyline(points: _route, strokeWidth: 5, color: K.brown700)]),
                          MarkerLayer(markers: [
                            if (_point(ride['dropoff']) != null)
                              Marker(point: _point(ride['dropoff'])!, width: 30, height: 30, child: const _Pin(label: 'B', color: Color(0xFFB5652B))),
                            if (_point(ride['driver_location']) != null)
                              Marker(point: _point(ride['driver_location'])!, width: 34, height: 34, child: const _Pin(icon: Icons.directions_car, color: Color(0xFF1D4ED8))),
                          ]),
                          const MapStyleButton(),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const MapCreditsText(),
                ]),
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin({this.label, this.icon, required this.color});
  final String? label;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
        child: icon != null ? Icon(icon, size: 16, color: Colors.white) : Text(label ?? '', style: kText(12, weight: FontWeight.w900, color: Colors.white)),
      );
}
