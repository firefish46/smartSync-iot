import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'dart:async';
import 'dart:math';

class FanPage extends StatefulWidget {
  const FanPage({super.key});

  @override
  State<FanPage> createState() => _FanPageState();
}

class _FanPageState extends State<FanPage> with SingleTickerProviderStateMixin {
  bool isFanOn = false;
  bool isAutoMode = false; // Temperature-based auto mode
  double fanWattage = 75.0; // Default: 75W fan
  double unitCost = 0.12; // Default: $0.12 per kWh
  double totalOnTimeHoursToday = 0.0; // Total hours fan was on today
  double totalOnTimeHoursMonth = 0.0; // Total hours fan was on this month
  double monthlyBill = 0.0; // Estimated monthly bill
  double temperature = 20.0; // Simulated temperature (°C)
  DateTime? _lastDailyReset;
  DateTime? _lastMonthlyReset;
  late AnimationController _controller;
  late Animation<double> _rotationAnimation;
  late Animation<double> _flickerAnimation;
  late final DatabaseReference _fanRef;
  late final DatabaseReference _onTimeTodayRef;
  late final DatabaseReference _onTimeMonthRef;
  late final DatabaseReference _billRef;
  late final DatabaseReference _tempRef;
  Timer? _onTimeTimer;
  Timer? _tempCheckTimer;
  final TextEditingController _wattageController = TextEditingController();
  final TextEditingController _unitCostController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Initialize Firebase Database references
    _fanRef = FirebaseDatabase.instance.ref('fan/status');
    _onTimeTodayRef = FirebaseDatabase.instance.ref('fan/totalOnTimeHoursToday');
    _onTimeMonthRef = FirebaseDatabase.instance.ref('fan/totalOnTimeHoursMonth');
    _billRef = FirebaseDatabase.instance.ref('fan/monthlyBill');
    _tempRef = FirebaseDatabase.instance.ref('fan/temperature');

    // Animation for fan rotation and flicker effect
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _rotationAnimation = Tween<double>(begin: 0, end: 2 * pi).animate(
      CurvedAnimation(parent: _controller, curve: Curves.linear),
    );
    _flickerAnimation = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine),
    );

    // Listen to Firebase for fan status
    _fanRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          isFanOn = snapshot.value as bool;
          if (isFanOn) {
            _controller.repeat();
          } else {
            _controller.stop();
          }
          _updateOnTimeTimer();
        });
      }
    });

    // Listen to Firebase for daily on-time
    _onTimeTodayRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          totalOnTimeHoursToday = (snapshot.value as num).toDouble();
        });
      }
    });

    // Listen to Firebase for monthly on-time
    _onTimeMonthRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          totalOnTimeHoursMonth = (snapshot.value as num).toDouble();
          _updateMonthlyBill();
        });
      }
    });

    // Listen to Firebase for monthly bill
    _billRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          monthlyBill = (snapshot.value as num).toDouble();
        });
      }
    });

    // Listen to Firebase for temperature
    _tempRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          temperature = (snapshot.value as num).toDouble();
        });
        if (isAutoMode) {
          _checkTemperature();
        }
      }
    });

    // Initialize input controllers with default values
    _wattageController.text = fanWattage.toString();
    _unitCostController.text = unitCost.toString();

    // Check and reset daily and monthly metrics
    _checkResets();

    // Start temperature check timer
    _startTempCheckTimer();

    // Start animation if fan is initially on
    if (isFanOn) _controller.repeat();
  }

  // Update the timer for tracking fan on-time
  void _updateOnTimeTimer() {
    _onTimeTimer?.cancel();
    if (isFanOn) {
      _onTimeTimer = Timer.periodic(const Duration(seconds: 60), (timer) async {
        setState(() {
          totalOnTimeHoursToday += 1 / 60; // Increment by 1 minute in hours
          totalOnTimeHoursMonth += 1 / 60;
        });
        try {
          await _onTimeTodayRef.set(totalOnTimeHoursToday);
          await _onTimeMonthRef.set(totalOnTimeHoursMonth);
          _updateMonthlyBill();
        } catch (e) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to update on-time: $e')),
          );
        }
      });
    }
  }

  // Calculate and update monthly bill
  void _updateMonthlyBill() async {
    // Energy (kWh) = Power (kW) * Time (hours)
    // Bill = Energy (kWh) * Unit cost ($/kWh)
    final energyKWh = (fanWattage / 1000) * totalOnTimeHoursMonth;
    final newBill = energyKWh * unitCost;
    setState(() {
      monthlyBill = newBill;
    });
    try {
      await _billRef.set(monthlyBill);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update monthly bill: $e')),
      );
    }
  }

  // Check and reset daily and monthly metrics
  void _checkResets() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final currentMonth = DateTime(now.year, now.month, 1);

    // Reset daily metrics
    if (_lastDailyReset == null || _lastDailyReset!.isBefore(today)) {
      setState(() {
        totalOnTimeHoursToday = 0.0;
        _lastDailyReset = today;
      });
      try {
        await _onTimeTodayRef.set(0.0);
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reset daily metrics: $e')),
        );
      }
    }

    // Reset monthly metrics
    if (_lastMonthlyReset == null || _lastMonthlyReset!.isBefore(currentMonth)) {
      setState(() {
        totalOnTimeHoursMonth = 0.0;
        monthlyBill = 0.0;
        _lastMonthlyReset = currentMonth;
      });
      try {
        await _onTimeMonthRef.set(0.0);
        await _billRef.set(0.0);
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reset monthly metrics: $e')),
        );
      }
    }
  }

  // Temperature-based automatic fan control
  void _startTempCheckTimer() {
    _tempCheckTimer?.cancel();
    _tempCheckTimer = Timer.periodic(const Duration(minutes: 1), (timer) async {
      if (isAutoMode) {
        _checkTemperature();
      }
    });
  }

  void _checkTemperature() async {
    bool shouldBeOn = temperature > 25.0; // On if temperature > 25°C
    if (shouldBeOn != isFanOn) {
      setState(() {
        isFanOn = shouldBeOn;
        if (isFanOn) {
          _controller.repeat();
        } else {
          _controller.stop();
        }
      });
      try {
        await _fanRef.set(isFanOn);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fan ${isFanOn ? "turned on" : "turned off"} due to temperature')),
        );
        _updateOnTimeTimer();
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update fan status: $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _onTimeTimer?.cancel();
    _tempCheckTimer?.cancel();
    _wattageController.dispose();
    _unitCostController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fan/AC Control')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            children: [
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return Container(
                    height: 200,
                    width: double.infinity,
                    alignment: Alignment.center,
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            center: Alignment.center,
                            radius: 0.8,
                            colors: isFanOn
                                ? [
                              Colors.blue.shade100.withOpacity(_flickerAnimation.value),
                              Colors.blue.shade300.withOpacity(_flickerAnimation.value * 0.7),
                            ]
                                : [
                              Colors.grey.shade300,
                              Colors.grey.shade200,
                            ],
                          ),
                          boxShadow: isFanOn
                              ? [
                            BoxShadow(
                              color: Colors.blue.shade200.withOpacity(0.4),
                              blurRadius: _flickerAnimation.value * 10,
                              spreadRadius: _flickerAnimation.value * 5,
                            ),
                          ]
                              : [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.2),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Stack(
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withOpacity(0.2),
                              ),
                            ),
                            CustomPaint(
                              painter: FanBladePainter(
                                rotation: _rotationAnimation.value,
                                opacity: isFanOn ? _flickerAnimation.value : 1.0,
                              ),
                              child: Stack(
                                children: [
                                  Positioned(
                                    top: 180,
                                    left: 0,
                                    right: 0,
                                    child: Center(
                                      child: Text(
                                        isFanOn ? "Fan Running" : "Fan Stopped",
                                        style: const TextStyle(
                                          fontSize: 16,
                                          color: Colors.black,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.timer),
                  title: const Text("Runtime Today"),
                  trailing: Text("${totalOnTimeHoursToday.toStringAsFixed(1)} hours"),
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.timer),
                  title: const Text("Total Runtime This Month"),
                  trailing: Text("${totalOnTimeHoursMonth.toStringAsFixed(1)} hours"),
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.electric_bolt),
                  title: const Text("Estimated Monthly Bill"),
                  trailing: Text("\$${monthlyBill.toStringAsFixed(2)}"),
                ),
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "Fan Settings",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _wattageController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: "Fan Wattage (W)",
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (value) {
                          setState(() {
                            fanWattage = double.tryParse(value) ?? fanWattage;
                            _updateMonthlyBill();
                          });
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _unitCostController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: "Unit Cost (\$/kWh)",
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (value) {
                          setState(() {
                            unitCost = double.tryParse(value) ?? unitCost;
                            _updateMonthlyBill();
                          });
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SwitchListTile(
                title: const Text("Temperature Auto Mode"),
                value: isAutoMode,
                activeColor: Colors.lightGreen,
                onChanged: (val) {
                  setState(() {
                    isAutoMode = val;
                    if (isAutoMode) {
                      _checkTemperature();
                    }
                  });
                },
              ),
              SwitchListTile(
                title: Text(isFanOn ? "Fan/AC ON" : "Fan/AC OFF"),
                value: isFanOn,
                activeColor: Colors.lightGreen,
                onChanged: isAutoMode
                    ? null
                    : (val) async {
                  setState(() {
                    isFanOn = val;
                    if (isFanOn) {
                      _controller.repeat();
                    } else {
                      _controller.stop();
                    }
                  });
                  try {
                    await _fanRef.set(isFanOn);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Fan ${isFanOn ? "turned on" : "turned off"} successfully')),
                    );
                    _updateOnTimeTimer();
                  } catch (e) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Failed to update fan status: $e')),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FanBladePainter extends CustomPainter {
  final double rotation;
  final double opacity;

  FanBladePainter({required this.rotation, required this.opacity});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.blue.shade600.withOpacity(opacity)
      ..style = PaintingStyle.fill;

    final center = Offset(size.width / 2, size.height / 2);
    final bladeLength = size.width * 0.35;
    const bladeWidth = 30.0;
    const numBlades = 10;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);

    for (int i = 0; i < numBlades; i++) {
      final angle = (2 * pi / numBlades) * i;
      final path = Path()
        ..moveTo(0, -bladeWidth / 2)
        ..lineTo(bladeLength, -bladeWidth / 2)
        ..quadraticBezierTo(
            bladeLength + 10, 0, bladeLength, bladeWidth / 2)
        ..lineTo(0, bladeWidth / 2)
        ..close();

      canvas.save();
      canvas.rotate(angle);
      canvas.drawPath(path, paint);
      canvas.restore();
    }

    // Draw center circle
    canvas.drawCircle(
      Offset.zero,
      12,
      Paint()..color = Colors.blue.shade800.withOpacity(opacity),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}