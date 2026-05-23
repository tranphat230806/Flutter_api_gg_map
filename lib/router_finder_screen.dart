import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

class RouteFinderScreen extends StatefulWidget {
  const RouteFinderScreen({super.key});

  @override
  State<RouteFinderScreen> createState() => _RouteFinderScreenState();
}

class _RouteFinderScreenState extends State<RouteFinderScreen> {
  final Completer<GoogleMapController> _controller = Completer();

  final Set<Marker> _markers = {};
  final Set<Polyline> _polylines = {};

  final TextEditingController _startController = TextEditingController();
  final TextEditingController _endController = TextEditingController();

  LatLng? _startLatLng;
  LatLng? _endLatLng;

  static const CameraPosition _initialPosition = CameraPosition(
    target: LatLng(10.7769, 106.7009), // TP.HCM mặc định
    zoom: 12,
  );

  @override
  void initState() {
    super.initState();
    _getCurrentLocation();
  }

  @override
  void dispose() {
    _startController.dispose();
    _endController.dispose();
    super.dispose();
  }

  // =========================
  // Lấy vị trí hiện tại
  // =========================
  Future<void> _getCurrentLocation() async {
    // 1. Kiểm tra xem GPS thiết bị có bật không
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;

    // 2. Xin quyền truy cập vị trí
    LocationPermission permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return;
    }

    // 3. Lấy vị trí
    Position position = await Geolocator.getCurrentPosition();

    // Kiểm tra widget còn hiển thị trên màn hình không trước khi setState
    if (!mounted) return;

    setState(() {
      _startLatLng = LatLng(position.latitude, position.longitude);
      _startController.text = '${position.latitude}, ${position.longitude}';
    });

    _addMarker(_startLatLng!, 'Xuất phát');
    _moveCamera(_startLatLng!);
  }

  // =========================
  // Thêm marker
  // =========================
  void _addMarker(LatLng position, String markerId) {
    setState(() {
      _markers.add(
        Marker(
          markerId: MarkerId(markerId),
          position: position,
          infoWindow: InfoWindow(title: markerId),
        ),
      );
    });
  }

  // =========================
  // Di chuyển camera
  // =========================
  Future<void> _moveCamera(LatLng position) async {
    final GoogleMapController controller = await _controller.future;
    controller.animateCamera(CameraUpdate.newLatLng(position));
  }

  // =========================
  // Tìm đường đi sử dụng OSRM API
  // =========================
  Future<void> _findRoute() async {
    if (_startController.text.isEmpty || _endController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng nhập cả hai điểm!')),
      );
      return;
    }

    try {
      List<String> start = _startController.text.split(',');
      List<String> end = _endController.text.split(',');

      // Kiểm tra định dạng chuỗi nhập vào hợp lệ (phải có đủ lat và lng)
      if (start.length != 2 || end.length != 2) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Vui lòng nhập toạ độ theo định dạng: lat, lng'),
          ),
        );
        return;
      }

      // Ép kiểu chuỗi sang số thực double công thức an toàn hơn
      double? startLat = double.tryParse(start[0].trim());
      double? startLng = double.tryParse(start[1].trim());
      double? endLat = double.tryParse(end[0].trim());
      double? endLng = double.tryParse(end[1].trim());

      if (startLat == null ||
          startLng == null ||
          endLat == null ||
          endLng == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Tọa độ không hợp lệ, vui lòng kiểm tra lại số liệu!',
            ),
          ),
        );
        return;
      }

      _startLatLng = LatLng(startLat, startLng);
      _endLatLng = LatLng(endLat, endLng);

      // CẤU HÌNH OSRM API URL
      // Chú ý: OSRM nhận định dạng (Kinh độ, Vĩ độ) tức là (Lng, Lat)
      final String url =
          'https://router.project-osrm.org/route/v1/driving/'
          '${_startLatLng!.longitude},${_startLatLng!.latitude};'
          '${_endLatLng!.longitude},${_endLatLng!.latitude}'
          '?overview=full&geometries=polyline';

      final response = await http.get(Uri.parse(url));

      // Bảo vệ app không bị crash nếu người dùng chuyển màn hình lúc đang call API
      if (!mounted) return;

      if (response.statusCode == 200) {
        Map<String, dynamic> data = jsonDecode(response.body);

        if (data['code'] == 'Ok' &&
            data['routes'] != null &&
            data['routes'].isNotEmpty) {
          // Lấy chuỗi mã hóa đường đi từ OSRM JSON
          String polylinePoints = data['routes'][0]['geometry'];

          List<LatLng> points = _decodePolyline(polylinePoints);

          setState(() {
            _markers.clear();
            _polylines.clear();

            _markers.add(
              Marker(
                markerId: const MarkerId('Xuất phát'),
                position: _startLatLng!,
                infoWindow: const InfoWindow(title: 'Xuất phát'),
              ),
            );

            _markers.add(
              Marker(
                markerId: const MarkerId('Đích đến'),
                position: _endLatLng!,
                infoWindow: const InfoWindow(title: 'Đích đến'),
              ),
            );

            _polylines.add(
              Polyline(
                polylineId: const PolylineId('route'),
                points: points,
                color: Colors.blue,
                width: 5,
              ),
            );
          });

          _moveCamera(_startLatLng!);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Không tìm thấy tuyến đường nào!')),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi khi gọi API: ${response.statusCode}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Đã xảy ra lỗi: $e')));
    }
  }

  // =========================
  // Giải mã Polyline (Thuật toán Google Polyline mã hóa tiêu chuẩn)
  // OSRM trả về chuỗi mã hóa định dạng tương thích hoàn toàn với hàm này.
  // =========================
  List<LatLng> _decodePolyline(String encoded) {
    List<LatLng> points = [];
    int index = 0;
    int len = encoded.length;
    int lat = 0;
    int lng = 0;

    while (index < len) {
      int b;
      int shift = 0;
      int result = 0;

      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);

      int dlat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lat += dlat;

      shift = 0;
      result = 0;

      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);

      int dlng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lng += dlng;

      points.add(LatLng(lat / 1E5, lng / 1E5));
    }

    return points;
  }

  // =========================
  // Giao diện người dùng (UI)
  // =========================
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Route Finder (OSRM)')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Column(
              children: [
                TextField(
                  controller: _startController,
                  decoration: const InputDecoration(
                    labelText: 'Điểm xuất phát (lat, lng)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _endController,
                  decoration: const InputDecoration(
                    labelText: 'Điểm đích (lat, lng)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _findRoute,
                    child: const Text('Tìm đường đi'),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: GoogleMap(
              initialCameraPosition: _initialPosition,
              markers: _markers,
              polylines: _polylines,
              myLocationEnabled: true,
              onMapCreated: (GoogleMapController controller) {
                _controller.complete(controller);
              },
            ),
          ),
        ],
      ),
    );
  }
}