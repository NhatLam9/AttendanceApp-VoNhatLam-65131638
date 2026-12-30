import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

double attendanceDistanceMeters(LatLng from, LatLng to) {
  const radians = math.pi / 180;
  final lat = math.sin((to.latitude - from.latitude) * radians / 2);
  final lon = math.sin((to.longitude - from.longitude) * radians / 2);
  final a =
      lat * lat +
      math.cos(from.latitude * radians) *
          math.cos(to.latitude * radians) *
          lon *
          lon;
  return 2 * 6371000 * math.asin(math.sqrt(a.clamp(0, 1)));
}

class AttendanceLocationMap extends StatelessWidget {
  const AttendanceLocationMap({
    super.key,
    required this.site,
    required this.radiusMeters,
    required this.device,
    required this.distanceMeters,
  });

  final LatLng site;
  final int radiusMeters;
  final LatLng? device;
  final double? distanceMeters;

  static const siteColor = Color(0xFF08786F);
  static const deviceColor = Color(0xFF1769CF);

  @override
  Widget build(BuildContext context) {
    final mapHeight = (MediaQuery.sizeOf(context).height * 0.32)
        .clamp(128.0, 224.0)
        .toDouble();
    // Keep the map focused on the assigned site if the device is far away.
    final extent = math.max(
      radiusMeters.toDouble(),
      math.min(distanceMeters ?? 0, 2000),
    );
    final mapLatitude = site.latitude.clamp(-85.0, 85.0).toDouble();
    final metersPerPixel = 156543.03 * math.cos(mapLatitude * math.pi / 180);
    final zoom = (math.log(metersPerPixel * 82 / extent) / math.ln2)
        .clamp(2.0, 19.0)
        .toDouble();

    return Semantics(
      label: 'Bản đồ điểm chấm công và bán kính cho phép',
      child: SizedBox(
        height: mapHeight,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: FlutterMap(
            options: MapOptions(
              initialCenter: LatLng(mapLatitude, site.longitude),
              initialZoom: zoom,
              minZoom: 2,
              maxZoom: 19,
              backgroundColor: const Color(0xFFE9EEF1),
              interactionOptions: const InteractionOptions(
                flags:
                    InteractiveFlag.drag |
                    InteractiveFlag.pinchZoom |
                    InteractiveFlag.doubleTapZoom,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.attendanceapp.attendance_mobile',
                maxNativeZoom: 19,
                panBuffer: 0,
              ),
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: site,
                    radius: radiusMeters.toDouble(),
                    useRadiusInMeter: true,
                    color: siteColor.withValues(alpha: 0.16),
                    borderColor: siteColor,
                    borderStrokeWidth: 2,
                  ),
                ],
              ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: site,
                    alignment: Alignment.topCenter,
                    width: 32,
                    height: 32,
                    child: const Icon(
                      Icons.location_on,
                      color: siteColor,
                      size: 32,
                    ),
                  ),
                  if (device case final LatLng position)
                    Marker(
                      point: position,
                      width: 18,
                      height: 18,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: deviceColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                      ),
                    ),
                ],
              ),
              const Align(
                alignment: Alignment.bottomRight,
                child: ColoredBox(
                  color: Color(0xEEFFFFFF),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Text(
                      '© OpenStreetMap contributors',
                      style: TextStyle(color: Color(0xFF304452), fontSize: 10),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
