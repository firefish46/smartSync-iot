import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'dart:async';
import 'dart:math';

class WaterPage extends StatefulWidget {
  const WaterPage({super.key});

  @override
  State<WaterPage> createState() => _WaterPageState();
}

class _WaterPageState extends State<WaterPage> with SingleTickerProviderStateMixin {
  bool isWaterOn = false;
  double waterLevel = 0.3; // Current water level (0.0 to 1.0)
  double waterUsageToday = 0.0; // Water usage in liters for today
  int levelChangesToday = 0; // Count of water level changes (up or down)
  late AnimationController _controller;
  late Animation<double> _waterLevelAnimation;
  late final DatabaseReference _waterRef;
  late final DatabaseReference _levelRef;
  late final DatabaseReference _usageRef;
  late final DatabaseReference _changesRef;
  double? _previousLevel; // Track previous water level for change detection
  DateTime? _lastResetDate;
  static const double tankCapacity = 500.0; // Tank capacity in liters

  @override
  void initState() {
    super.initState();
    // Initialize Firebase Database references
    _waterRef = FirebaseDatabase.instance.ref('water/status');
    _levelRef = FirebaseDatabase.instance.ref('water/level');
    _usageRef = FirebaseDatabase.instance.ref('water/usageToday');
    _changesRef = FirebaseDatabase.instance.ref('water/levelChangesToday');

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();

    // Animation now uses the actual waterLevel
    _waterLevelAnimation = Tween<double>(
      begin: waterLevel,
      end: waterLevel,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    ));

    // Listen to Firebase for water status
    _waterRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          isWaterOn = snapshot.value as bool;
          _controller.forward(from: 0);
        });
      }
    });

    // Listen to Firebase for water level
    _levelRef.onValue.listen((event) async {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        final newLevel = (snapshot.value as num).toDouble();
        if (_previousLevel != null && newLevel != _previousLevel) {
          // Calculate water usage based on level change
          final levelChange = newLevel - _previousLevel!;
          final usageChange = levelChange.abs() * tankCapacity; // Convert to liters
          setState(() {
            waterLevel = newLevel;
            waterUsageToday += usageChange;
            levelChangesToday += 1; // Increment change counter
            _waterLevelAnimation = Tween<double>(
              begin: _waterLevelAnimation.value,
              end: waterLevel,
            ).animate(CurvedAnimation(
              parent: _controller,
              curve: Curves.easeInOut,
            ));
            _controller.forward(from: 0);
          });
          // Update Firebase with usage and change count
          try {
            await _usageRef.set(waterUsageToday);
            await _changesRef.set(levelChangesToday);
          } catch (e) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Failed to update usage or changes: $e')),
            );
          }
        } else {
          setState(() {
            waterLevel = newLevel;
            _waterLevelAnimation = Tween<double>(
              begin: _waterLevelAnimation.value,
              end: waterLevel,
            ).animate(CurvedAnimation(
              parent: _controller,
              curve: Curves.easeInOut,
            ));
            _controller.forward(from: 0);
          });
        }
        _previousLevel = newLevel;

        // Automatically toggle water status based on level
        if (waterLevel < 0.30 && !isWaterOn) {
          setState(() {
            isWaterOn = true;
          });
          try {
            await _waterRef.set(true);
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Water supply turned on: level below 30%')),
            );
          } catch (e) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Failed to update water status: $e')),
            );
          }
        } else if (waterLevel > 0.90 && isWaterOn) {
          setState(() {
            isWaterOn = false;
          });
          try {
            await _waterRef.set(false);
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Water supply turned off: level above 90%')),
            );
          } catch (e) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Failed to update water status: $e')),
            );
          }
        }
      }
    });

    // Listen to Firebase for water usage and level changes
    _usageRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          waterUsageToday = (snapshot.value as num).toDouble();
        });
      }
    });

    _changesRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          levelChangesToday = (snapshot.value as num).toInt();
        });
      }
    });

    // Check and reset daily usage and change count
    _checkDailyReset();
  }

  // Check and reset water usage and level changes daily
  void _checkDailyReset() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (_lastResetDate == null || _lastResetDate!.isBefore(today)) {
      setState(() {
        waterUsageToday = 0.0;
        levelChangesToday = 0;
        _lastResetDate = today;
      });
      try {
        await _usageRef.set(0.0);
        await _changesRef.set(0);
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reset water usage or changes: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Water Supply Control')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Container(
              height: 200,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.lightBlue.shade100,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.teal.shade700),
              ),
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return CustomPaint(
                    painter: WaterWavePainter(
                      waveProgress: _controller.value,
                      waterLevel: _waterLevelAnimation.value,
                    ),
                    child: Center(
                      child: Text(
                        "${(waterLevel * 100).toInt()}% Full",
                        style: const TextStyle(
                          fontSize: 16,
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),
            Card(
              child: ListTile(
                leading: const Icon(Icons.water_drop),
                title: const Text("Water Usage Today"),
                trailing: Text("${waterUsageToday.toStringAsFixed(1)}L"),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.swap_vert),
                title: const Text("Level Changes Today"),
                trailing: Text("$levelChangesToday"),
              ),
            ),
            const SizedBox(height: 20),
            SwitchListTile(
              title: Text(isWaterOn ? "Water Supply ON" : "Water Supply OFF"),
              value: isWaterOn,
              activeColor: Colors.teal,
              onChanged: waterLevel > 0.9 ? null : (val) async {
                setState(() {
                  isWaterOn = val;
                  _controller.forward(from: 0);
                });
                try {
                  await _waterRef.set(isWaterOn);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Water supply ${isWaterOn ? "turned on" : "turned off"} successfully')),
                  );
                } catch (e) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Failed to update water status: $e')),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class WaterWavePainter extends CustomPainter {
  final double waveProgress;
  final double waterLevel;

  WaterWavePainter({required this.waveProgress, required this.waterLevel});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.lightBlueAccent.shade400
      ..style = PaintingStyle.fill;

    final path = Path();
    final waveHeight = 10.0; // Amplitude of the wave
    final waveFrequency = 2.0; // Number of waves

    // Calculate the y position based on water level (0.0 to 1.0)
    final baseY = size.height * (1 - waterLevel);

    path.moveTo(0, baseY);

    // Create sine wave
    for (double x = 0; x <= size.width; x++) {
      final waveY = baseY +
          sin((x / size.width * 2 * pi * waveFrequency) +
              (waveProgress * 2 * pi)) *
              waveHeight;
      path.lineTo(x, waveY);
    }

    // Complete the path
    path.lineTo(size.width, size.height);
    path.lineTo(0, size.height);
    path.close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}