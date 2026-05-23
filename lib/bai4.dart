import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class Bai4 extends StatefulWidget {
  const Bai4({super.key});

  @override
  State<Bai4> createState() => _Bai4State();
}

class _Bai4State extends State<Bai4> {
  GoogleMapController? mapController;

  final startController = TextEditingController();
  final endController = TextEditingController();

  final Set<Marker> markers = {};
  final Set<Polyline> polylines = {};

  LatLng? start;
  LatLng? end;

  String distance = "";
  String duration = "";

  String selectedVehicle = "driving";

  Database? db;

  static const CameraPosition initPos = CameraPosition(
    target: LatLng(10.7769, 106.7009),
    zoom: 13,
  );

  // =========================
  // INIT SQLITE
  // =========================

  @override
  void initState() {
    super.initState();
    initDatabase();
  }

  Future<void> initDatabase() async {
    final databasePath = await getDatabasesPath();

    final path = p.join(databasePath, "routes.db");

    db = await openDatabase(
      path,
      version: 1,
      onCreate: (database, version) async {
        await database.execute('''
          CREATE TABLE favorites(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            start TEXT,
            end TEXT,
            distance TEXT,
            duration TEXT,
            vehicle TEXT
          )
        ''');
      },
    );
  }

  // =========================
  // GEOCODING
  // =========================

  Future<LatLng?> geocodeAddress(String address) async {
    final url =
        "https://nominatim.openstreetmap.org/search?q=$address&format=json&limit=1";

    final response = await http.get(
      Uri.parse(url),
      headers: {
        "User-Agent": "Flutter App",
      },
    );

    final data = jsonDecode(response.body);

    if (data.isEmpty) return null;

    final lat = double.parse(data[0]["lat"]);
    final lon = double.parse(data[0]["lon"]);

    return LatLng(lat, lon);
  }

  // =========================
  // GET ROUTE
  // =========================

  Future<void> getRoute() async {
    start = await geocodeAddress(startController.text);

    end = await geocodeAddress(endController.text);

    if (start == null || end == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Không tìm thấy địa chỉ")),
      );
      return;
    }

    markers.clear();
    polylines.clear();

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

    // =========================
    // OSRM PROFILE
    // =========================

    String profile = "driving";

    if (selectedVehicle == "walking") {
      profile = "foot";
    }

    if (selectedVehicle == "motorcycle") {
      profile = "driving";
    }

    final url =
        "https://router.project-osrm.org/route/v1/"
        "$profile/"
        "${start!.longitude},${start!.latitude};"
        "${end!.longitude},${end!.latitude}"
        "?overview=full&geometries=polyline";

    try {
      final response = await http.get(Uri.parse(url));

      final data = jsonDecode(response.body);

      if (data["code"] != "Ok") {
        throw Exception("Không tìm thấy tuyến đường");
      }

      final route = data["routes"][0];

      final points = decodePolyline(route["geometry"]);

      setState(() {
        distance =
            "${(route["distance"] / 1000).toStringAsFixed(2)} km";

        duration =
            "${(route["duration"] / 60).toStringAsFixed(0)} phút";

        polylines.add(
          Polyline(
            polylineId: const PolylineId("route"),
            points: points,
            color: Colors.blue,
            width: 5,
          ),
        );
      });

      mapController?.animateCamera(
        CameraUpdate.newLatLngBounds(
          boundsFromLatLngList(points),
          60,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(
        SnackBar(content: Text("Lỗi: $e")),
      );
    }
  }

  // =========================
  // SAVE FAVORITE
  // =========================

  Future<void> saveFavorite() async {
    if (db == null) return;

    await db!.insert("favorites", {
      "start": startController.text,
      "end": endController.text,
      "distance": distance,
      "duration": duration,
      "vehicle": selectedVehicle,
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Đã lưu tuyến đường")),
    );
  }

  // =========================
  // SHOW FAVORITES
  // =========================

  Future<void> showFavorites() async {
    final routes = await db!.query("favorites");

    showModalBottomSheet(
      context: context,
      builder: (_) {
        return ListView.builder(
          itemCount: routes.length,
          itemBuilder: (_, index) {
            final route = routes[index];

            return ListTile(
              title: Text(
                "${route["start"]} → ${route["end"]}",
              ),
              subtitle: Text(
                "${route["distance"]} - ${route["duration"]}",
              ),
              trailing: Text(route["vehicle"].toString()),
              onTap: () {
                startController.text =
                    route["start"].toString();

                endController.text =
                    route["end"].toString();

                Navigator.pop(context);

                getRoute();
              },
            );
          },
        );
      },
    );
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

    return LatLngBounds(
      southwest: LatLng(x0, y0),
      northeast: LatLng(x1, y1),
    );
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

      int dlat =
          ((result & 1) != 0)
              ? ~(result >> 1)
              : (result >> 1);

      lat += dlat;

      shift = 0;
      result = 0;

      do {
        b = encoded.codeUnitAt(index++) - 63;

        result |= (b & 0x1f) << shift;

        shift += 5;
      } while (b >= 0x20);

      int dlng =
          ((result & 1) != 0)
              ? ~(result >> 1)
              : (result >> 1);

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
      appBar: AppBar(
        title: const Text("Bài 4"),
        actions: [
          IconButton(
            onPressed: showFavorites,
            icon: const Icon(Icons.favorite),
          )
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                TextField(
                  controller: startController,
                  decoration: const InputDecoration(
                    labelText: "Điểm đi",
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 10),

                TextField(
                  controller: endController,
                  decoration: const InputDecoration(
                    labelText: "Điểm đến",
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 10),

                DropdownButtonFormField(
                  value: selectedVehicle,
                  items: const [
                    DropdownMenuItem(
                      value: "driving",
                      child: Text("Ô tô"),
                    ),
                    DropdownMenuItem(
                      value: "walking",
                      child: Text("Đi bộ"),
                    ),
                    DropdownMenuItem(
                      value: "motorcycle",
                      child: Text("Xe máy"),
                    ),
                  ],
                  onChanged: (value) {
                    setState(() {
                      selectedVehicle = value!;
                    });
                  },
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: "Phương tiện",
                  ),
                ),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: getRoute,
                    child: const Text("Tìm đường"),
                  ),
                ),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: saveFavorite,
                    child: const Text("Lưu yêu thích"),
                  ),
                ),

                const SizedBox(height: 10),

                Text("Khoảng cách: $distance"),

                Text("Thời gian: $duration"),
              ],
            ),
          ),

          Expanded(
            child: GoogleMap(
              initialCameraPosition: initPos,
              onMapCreated: (controller) {
                mapController = controller;
              },
              markers: markers,
              polylines: polylines,
              myLocationEnabled: true,
            ),
          ),
        ],
      ),
    );
  }
}