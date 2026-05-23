import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

class Bai3 extends StatefulWidget {
  const Bai3({super.key});

  @override
  State<Bai3> createState() => _Bai3State();
}

class _Bai3State extends State<Bai3> {
  GoogleMapController? mapController;

  final startController = TextEditingController();
  final endController = TextEditingController();

  final Set<Marker> markers = {};
  final Set<Polyline> polylines = {};
  final searchController = TextEditingController();
  LatLng? start;
  LatLng? end;

  bool pickMode = false;

  String distance = "";
  String duration = "";

  static const CameraPosition initPos = CameraPosition(
    target: LatLng(10.7769, 106.7009),
    zoom: 13,
  );

  // =========================
  // PARSE LAT LNG
  // =========================
  LatLng? parseLatLng(String text) {
    try {
      final parts = text.split(',');

      if (parts.length != 2) return null;

      final lat = double.parse(parts[0].trim());
      final lng = double.parse(parts[1].trim());

      return LatLng(lat, lng);
    } catch (e) {
      return null;
    }
  }

  // =========================
  // MAP TAP
  // =========================
  void onMapTap(LatLng pos) {
    if (!pickMode) return;

    setState(() {
      end = pos;

      endController.text = "${pos.latitude},${pos.longitude}";

      markers.removeWhere((m) => m.markerId.value == "end");

      markers.add(
        Marker(
          markerId: const MarkerId("end"),
          position: pos,
          infoWindow: const InfoWindow(title: "Điểm đến"),
        ),
      );

      pickMode = false;
    });
  }

  Future<void> searchNearbyPlaces() async {
    // Parse điểm bắt đầu
    start = parseLatLng(startController.text);

    if (start == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Nhập điểm đi trước")));
      return;
    }

    final keyword = searchController.text.trim();

    if (keyword.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Nhập từ khóa tìm kiếm")));
      return;
    }

    // =========================
    // BUILD TAG
    // =========================

    String buildTag(String keyword) {
      switch (keyword.toLowerCase()) {
        case "hotel":
        case "khách sạn":
          return '["tourism"="hotel"]';

        case "cafe":
          return '["amenity"="cafe"]';

        case "restaurant":
        case "quán ăn":
          return '["amenity"="restaurant"]';

        case "hospital":
        case "bệnh viện":
          return '["amenity"="hospital"]';

        case "atm":
          return '["amenity"="atm"]';

        case "bank":
          return '["amenity"="bank"]';

        case "school":
          return '["amenity"="school"]';

        default:
          return '["name"~"$keyword",i]';
      }
    }

    final tag = buildTag(keyword);

    // =========================
    // QUERY
    // =========================

    final query =
        '''
[out:json][timeout:25];

(
  node$tag(around:2000,${start!.latitude},${start!.longitude});
  way$tag(around:2000,${start!.latitude},${start!.longitude});
  relation$tag(around:2000,${start!.latitude},${start!.longitude});
);

out center;
''';

    final url = "https://lz4.overpass-api.de/api/interpreter";
    try {
      final response = await http.post(
        Uri.parse(url),

        headers: {"Content-Type": "application/x-www-form-urlencoded"},

        body: {"data": query},
      );

      // =========================
      // DEBUG
      // =========================

      print(response.body);

      // =========================
      // CHECK STATUS
      // =========================

      if (response.statusCode != 200) {
        throw Exception("HTTP ${response.statusCode}");
      }

      // =========================
      // CHECK HTML ERROR
      // =========================

      if (response.body.startsWith("<!DOCTYPE html") ||
          response.body.startsWith("<html")) {
        throw Exception("Overpass API trả HTML lỗi");
      }

      // =========================
      // JSON
      // =========================

      final data = jsonDecode(response.body);

      final elements = data["elements"];

      if (elements == null || elements.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Không tìm thấy địa điểm")),
        );

        return;
      }

      setState(() {
        // Xóa marker cũ
        markers.removeWhere((m) => m.markerId.value.startsWith("place_"));

        for (var e in elements) {
          // =========================
          // WAY / RELATION SUPPORT
          // =========================

          final lat = e["lat"] ?? e["center"]?["lat"];

          final lon = e["lon"] ?? e["center"]?["lon"];

          // bỏ phần tử lỗi
          if (lat == null || lon == null) {
            continue;
          }

          final name = e["tags"]?["name"] ?? keyword;

          markers.add(
            Marker(
              markerId: MarkerId("place_${e["id"]}"),

              position: LatLng(lat.toDouble(), lon.toDouble()),

              infoWindow: InfoWindow(title: name),

              icon: BitmapDescriptor.defaultMarkerWithHue(
                BitmapDescriptor.hueAzure,
              ),
            ),
          );
        }
      });

      // =========================
      // CAMERA
      // =========================

      final first = elements.first;

      final firstLat = first["lat"] ?? first["center"]?["lat"];

      final firstLon = first["lon"] ?? first["center"]?["lon"];

      if (firstLat != null && firstLon != null) {
        mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(
            LatLng(firstLat.toDouble(), firstLon.toDouble()),
            14,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Search lỗi: $e")));
    }
  }
  // =========================
  // GET ROUTE
  // =========================

  Future<void> getRoute() async {
    // PARSE KHI BẤM NÚT
    start = parseLatLng(startController.text);
    end = parseLatLng(endController.text);

    if (start == null || end == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Sai định dạng tọa độ")));
      return;
    }

    // CLEAR OLD
    markers.clear();
    polylines.clear();

    // ADD MARKERS
    markers.add(
      Marker(
        markerId: const MarkerId("start"),
        position: start!,
        infoWindow: const InfoWindow(title: "Điểm đi"),
      ),
    );

    markers.add(
      Marker(
        markerId: const MarkerId("end"),
        position: end!,
        infoWindow: const InfoWindow(title: "Điểm đến"),
      ),
    );

    setState(() {});

    // API
    final url =
        "https://router.project-osrm.org/route/v1/driving/"
        "${start!.longitude},${start!.latitude};"
        "${end!.longitude},${end!.latitude}"
        "?overview=full&geometries=polyline";

    try {
      final response = await http.get(Uri.parse(url));

      final data = jsonDecode(response.body);

      if (data["code"] != "Ok") {
        throw Exception("Không tìm được đường");
      }

      final route = data["routes"][0];

      final points = decodePolyline(route["geometry"]);

      setState(() {
        distance = "${(route["distance"] / 1000).toStringAsFixed(2)} km";

        duration = "${(route["duration"] / 60).toStringAsFixed(0)} phút";

        polylines.add(
          Polyline(
            polylineId: const PolylineId("route"),
            points: points,
            color: Colors.blue,
            width: 5,
          ),
        );
      });

      // MOVE CAMERA
      mapController?.animateCamera(
        CameraUpdate.newLatLngBounds(boundsFromLatLngList(points), 60),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Lỗi: $e")));
    }
  }

  // =========================
  // BOUNDS
  // =========================
  LatLngBounds boundsFromLatLngList(List<LatLng> list) {
    double x0 = list.first.latitude;
    double x1 = list.first.latitude;
    double y0 = list.first.longitude;
    double y1 = list.first.longitude;

    for (LatLng latLng in list) {
      if (latLng.latitude > x1) x1 = latLng.latitude;
      if (latLng.latitude < x0) x0 = latLng.latitude;
      if (latLng.longitude > y1) y1 = latLng.longitude;
      if (latLng.longitude < y0) y0 = latLng.longitude;
    }

    return LatLngBounds(southwest: LatLng(x0, y0), northeast: LatLng(x1, y1));
  }

  // =========================
  // DECODE POLYLINE
  // =========================
  List<LatLng> decodePolyline(String encoded) {
    List<LatLng> poly = [];

    int index = 0;
    int lat = 0;
    int lng = 0;

    while (index < encoded.length) {
      int b;
      int shift = 0;
      int result = 0;

      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);

      int dlat = ((result & 1) != 0) ? ~(result >> 1) : (result >> 1);

      lat += dlat;

      shift = 0;
      result = 0;

      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);

      int dlng = ((result & 1) != 0) ? ~(result >> 1) : (result >> 1);

      lng += dlng;

      poly.add(LatLng(lat / 1E5, lng / 1E5));
    }

    return poly;
  }

  // =========================
  // UI
  // =========================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Route Fix Working")),
      body: Column(
        children: [
          // INPUT
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                TextField(
                  controller: startController,
                  decoration: const InputDecoration(
                    labelText: "Điểm đi (lat,lng)",
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 10),

                TextField(
                  controller: endController,
                  decoration: InputDecoration(
                    labelText: "Điểm đến",
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.map),
                      onPressed: () {
                        setState(() {
                          pickMode = true;
                        });

                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text("Chạm map để chọn điểm đến"),
                          ),
                        );
                      },
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: getRoute,
                    child: const Text("Vẽ đường"),
                  ),
                ),

                const SizedBox(height: 10),

                TextField(
                  controller: searchController,
                  decoration: InputDecoration(
                    labelText: "Tìm gần bạn",
                    hintText: "hotel, cafe, atm...",
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.search),
                      onPressed: searchNearbyPlaces,
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                Text("Khoảng cách: $distance"),

                Text("Thời gian: $duration"),
              ],
            ),
          ),

          // MAP
          Expanded(
            child: GoogleMap(
              initialCameraPosition: initPos,
              onMapCreated: (controller) {
                mapController = controller;
              },
              markers: markers,
              polylines: polylines,
              onTap: onMapTap,
              myLocationEnabled: true,
            ),
          ),
        ],
      ),
    );
  }
}
