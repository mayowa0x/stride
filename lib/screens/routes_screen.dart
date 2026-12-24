import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RoutesScreen extends StatefulWidget {
  const RoutesScreen({super.key});

  @override
  State<RoutesScreen> createState() => _RoutesScreenState();
}

class _RoutesScreenState extends State<RoutesScreen> {
  static const _routesKey = 'stride.saved_routes';

  StreamSubscription<Position>? _locationSubscription;
  final List<Position> _currentRoute = [];
  List<Map<String, dynamic>> _savedRoutes = [];
  bool _recording = false;
  bool _loading = true;
  String? _message;
  DateTime? _startedAt;

  @override
  void initState() {
    super.initState();
    _loadRoutes();
  }

  Future<void> _loadRoutes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_routesKey) ?? [];
    setState(() {
      _savedRoutes =
          raw.map((item) => jsonDecode(item) as Map<String, dynamic>).toList()
            ..sort(
              (a, b) => (b['startedAt'] as String).compareTo(
                a['startedAt'] as String,
              ),
            );
      _loading = false;
    });
  }

  double get _distanceMeters {
    var distance = 0.0;
    for (var index = 1; index < _currentRoute.length; index++) {
      distance += Geolocator.distanceBetween(
        _currentRoute[index - 1].latitude,
        _currentRoute[index - 1].longitude,
        _currentRoute[index].latitude,
        _currentRoute[index].longitude,
      );
    }
    return distance;
  }

  Future<bool> _requestLocation() async {
    var serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      setState(() => _message = 'Turn on location services to record routes.');
      return false;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      setState(() => _message = 'Location permission is required.');
      return false;
    }
    return true;
  }

  Future<void> _toggleRecording() async {
    if (_recording) {
      await _stopRecording();
      return;
    }
    if (!await _requestLocation()) return;

    _currentRoute.clear();
    _startedAt = DateTime.now();
    setState(() {
      _recording = true;
      _message = null;
    });

    _locationSubscription =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best,
            distanceFilter: 8,
          ),
        ).listen((position) {
          if (_currentRoute.isNotEmpty) {
            final previous = _currentRoute.last;
            final distance = Geolocator.distanceBetween(
              previous.latitude,
              previous.longitude,
              position.latitude,
              position.longitude,
            );
            if (distance < 5) return;
          }
          setState(() => _currentRoute.add(position));
        });
  }

  Future<void> _stopRecording() async {
    await _locationSubscription?.cancel();
    _locationSubscription = null;
    setState(() => _recording = false);

    if (_currentRoute.length < 2) {
      setState(() => _message = 'Walk a little farther before saving a route.');
      return;
    }

    final startedAt = _startedAt ?? DateTime.now();
    final endedAt = DateTime.now();
    final points = _currentRoute
        .map(
          (position) => {
            'latitude': position.latitude,
            'longitude': position.longitude,
            'timestamp': position.timestamp.toIso8601String(),
          },
        )
        .toList();
    final route = <String, dynamic>{
      'id': startedAt.millisecondsSinceEpoch.toString(),
      'startedAt': startedAt.toIso8601String(),
      'endedAt': endedAt.toIso8601String(),
      'distanceMeters': _distanceMeters,
      'points': points,
    };

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_routesKey) ?? [];
    raw.insert(0, jsonEncode(route));
    await prefs.setStringList(_routesKey, raw);
    setState(() {
      _savedRoutes.insert(0, route);
      _message = 'Route saved.';
      _currentRoute.clear();
    });

    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('routes')
          .doc(route['id'] as String)
          .set({
            'startedAt': route['startedAt'],
            'endedAt': route['endedAt'],
            'distanceMeters': route['distanceMeters'],
            'pointCount': points.length,
            'updatedAt': FieldValue.serverTimestamp(),
          });
    }
  }

  Future<void> _deleteRoute(Map<String, dynamic> route) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_routesKey) ?? [];
    raw.removeWhere((item) {
      final decoded = jsonDecode(item) as Map<String, dynamic>;
      return decoded['id'] == route['id'];
    });
    await prefs.setStringList(_routesKey, raw);
    setState(
      () => _savedRoutes.removeWhere((item) => item['id'] == route['id']),
    );

    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('routes')
          .doc(route['id'] as String)
          .delete();
    }
  }

  void _showRouteDetails(Map<String, dynamic> route) {
    final points = ((route['points'] as List<dynamic>? ?? [])).map((point) {
      final map = point as Map<String, dynamic>;
      return LatLng(
        (map['latitude'] as num).toDouble(),
        (map['longitude'] as num).toDouble(),
      );
    }).toList();
    if (points.isEmpty) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF151B2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: SizedBox(
          height: 470,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: _RouteMap(points: points),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Builder(
                        builder: (_) {
                          final distance =
                              (route['distanceMeters'] as num?)?.toDouble() ??
                              0.0;
                          final start = DateTime.parse(
                            route['startedAt'] as String,
                          );
                          final end = DateTime.parse(
                            route['endedAt'] as String,
                          );
                          final elapsed = end.difference(start);
                          final pace = distance > 0
                              ? elapsed.inSeconds / 60 / (distance / 1000)
                              : 0.0;
                          return Row(
                            children: [
                              Expanded(
                                child: _RouteMetric(
                                  label: 'Distance',
                                  value:
                                      '${(distance / 1000).toStringAsFixed(2)} km',
                                ),
                              ),
                              Expanded(
                                child: _RouteMetric(
                                  label: 'Duration',
                                  value:
                                      '${elapsed.inMinutes}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}',
                                ),
                              ),
                              Expanded(
                                child: _RouteMetric(
                                  label: 'Avg pace',
                                  value: '${pace.toStringAsFixed(1)} min/km',
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _locationSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final distanceKm = _distanceMeters / 1000;
    final elapsed = _startedAt == null
        ? Duration.zero
        : DateTime.now().difference(_startedAt!);
    final elapsedText =
        '${elapsed.inMinutes.toString().padLeft(2, '0')}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text(
          'Walking routes',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(
                colors: [Color(0xFF1B2A42), Color(0xFF151B2E)],
              ),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: [
                Container(
                  width: 150,
                  height: 150,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _recording
                        ? const Color(0xFF6EE7A8).withValues(alpha: 0.12)
                        : Colors.white.withValues(alpha: 0.04),
                    border: Border.all(
                      color: _recording
                          ? const Color(0xFF6EE7A8)
                          : Colors.white12,
                      width: 2,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _recording
                            ? Icons.stop_rounded
                            : Icons.play_arrow_rounded,
                        size: 42,
                        color: _recording
                            ? const Color(0xFFFF7A90)
                            : const Color(0xFF6EE7A8),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _recording ? elapsedText : 'READY',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _RouteMetric(
                      label: 'Distance',
                      value: '${distanceKm.toStringAsFixed(2)} km',
                    ),
                    const SizedBox(width: 28),
                    _RouteMetric(
                      label: 'Points',
                      value: '${_currentRoute.length}',
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (_currentRoute.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: SizedBox(
                      height: 180,
                      child: _RouteMap(
                        points: _currentRoute
                            .map(
                              (position) =>
                                  LatLng(position.latitude, position.longitude),
                            )
                            .toList(),
                        recording: _recording,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: _toggleRecording,
                    style: FilledButton.styleFrom(
                      backgroundColor: _recording
                          ? const Color(0xFFFF7A90)
                          : const Color(0xFF6EE7A8),
                      foregroundColor: const Color(0xFF0B1020),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      _recording ? 'Stop and save route' : 'Start route',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_message != null) ...[
            const SizedBox(height: 12),
            Text(_message!, style: const TextStyle(color: Colors.white54)),
          ],
          const SizedBox(height: 22),
          const Text(
            'Route history',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_savedRoutes.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'No routes recorded yet.',
                style: TextStyle(color: Colors.white54),
              ),
            )
          else
            for (final route in _savedRoutes)
              _RouteCard(
                route: route,
                onDelete: () => _deleteRoute(route),
                onOpen: () => _showRouteDetails(route),
              ),
        ],
      ),
    );
  }
}

class _RouteMetric extends StatelessWidget {
  const _RouteMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
      ],
    );
  }
}

class _RouteCard extends StatelessWidget {
  const _RouteCard({
    required this.route,
    required this.onDelete,
    required this.onOpen,
  });

  final Map<String, dynamic> route;
  final VoidCallback onDelete;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final startedAt = DateTime.parse(route['startedAt'] as String).toLocal();
    final distance = (route['distanceMeters'] as num).toDouble();
    final points = (route['points'] as List<dynamic>? ?? []);
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF151B2E),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white10),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: Color(0xFF1B2A42),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.route_rounded, color: Color(0xFF8EA7FF)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    DateFormat('EEE, MMM d · HH:mm').format(startedAt),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${(distance / 1000).toStringAsFixed(2)} km · ${points.length} points',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Delete route',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteMap extends StatelessWidget {
  const _RouteMap({required this.points, this.recording = false});

  final List<LatLng> points;
  final bool recording;

  LatLng get _center {
    if (points.isEmpty) return const LatLng(9.0820, 8.6753);
    var lat = 0.0;
    var lng = 0.0;
    for (final point in points) {
      lat += point.latitude;
      lng += point.longitude;
    }
    return LatLng(lat / points.length, lng / points.length);
  }

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      options: MapOptions(initialCenter: _center, initialZoom: 15),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.mayowa0x.stride',
        ),
        if (points.isNotEmpty)
          MarkerLayer(
            markers: [
              Marker(
                point: points.first,
                width: 36,
                height: 36,
                child: const Icon(
                  Icons.trip_origin_rounded,
                  color: Color(0xFF6EE7A8),
                  size: 28,
                ),
              ),
              Marker(
                point: points.last,
                width: 36,
                height: 36,
                child: const Icon(
                  Icons.location_on_rounded,
                  color: Color(0xFFFF7A90),
                  size: 30,
                ),
              ),
            ],
          ),
        if (points.length > 1)
          PolylineLayer(
            polylines: [
              Polyline(
                points: points,
                strokeWidth: recording ? 6 : 5,
                color: recording
                    ? const Color(0xFF6EE7A8)
                    : const Color(0xFF8EA7FF),
              ),
            ],
          ),
      ],
    );
  }
}
