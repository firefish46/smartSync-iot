import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'dart:async';

class LightPage extends StatefulWidget {
  const LightPage({super.key});

  @override
  State<LightPage> createState() => _LightPageState();
}

class _LightPageState extends State<LightPage> with SingleTickerProviderStateMixin {
  bool isLightOn = false;
  double bulbWattage = 60.0; // Default: 60W bulb
  double unitCost = 0.12; // Default: $0.12 per kWh
  double totalOnTimeHoursMonth = 0.0; // Total hours light was on this month
  double monthlyBill = 0.0; // Estimated monthly bill
  DateTime? _lastResetDate;
  late final DatabaseReference _lightRef;
  late final DatabaseReference _onTimeRef;
  late final DatabaseReference _billRef;
  late AnimationController _animationController;
  late Animation<double> _glowAnimation;
  late Animation<Color?> _colorAnimation;
  Timer? _onTimeTimer;
  Timer? _dayNightTimer;
  final TextEditingController _wattageController = TextEditingController();
  final TextEditingController _unitCostController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Initialize Firebase Database references
    _lightRef = FirebaseDatabase.instance.ref('light/status');
    _onTimeRef = FirebaseDatabase.instance.ref('light/totalOnTimeHoursMonth');
    _billRef = FirebaseDatabase.instance.ref('light/monthlyBill');

    // Animation for glowing and flicker effect
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);
    _glowAnimation = Tween<double>(begin: 8.0, end: 16.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOutSine),
    );
    _colorAnimation = ColorTween(
      begin: Colors.yellow.shade300,
      end: Colors.yellow.shade100,
    ).animate(_animationController);

    // Listen to Firebase for light status
    _lightRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          isLightOn = snapshot.value as bool;
          _updateOnTimeTimer();
        });
      }
    });

    // Listen to Firebase for total on-time
    _onTimeRef.onValue.listen((event) {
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

    // Initialize input controllers with default values
    _wattageController.text = bulbWattage.toString();
    _unitCostController.text = unitCost.toString();

    // Check and reset monthly metrics
    _checkMonthlyReset();

    // Start day/night timer
    _startDayNightTimer();
  }

  // Update the timer for tracking light on-time
  void _updateOnTimeTimer() {
    _onTimeTimer?.cancel();
    if (isLightOn) {
      _onTimeTimer = Timer.periodic(const Duration(seconds: 60), (timer) async {
        setState(() {
          totalOnTimeHoursMonth += 1 / 60; // Increment by 1 minute in hours
        });
        try {
          await _onTimeRef.set(totalOnTimeHoursMonth);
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
    final energyKWh = (bulbWattage / 1000) * totalOnTimeHoursMonth;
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

  // Check and reset monthly metrics
  void _checkMonthlyReset() async {
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month, 1);
    if (_lastResetDate == null || _lastResetDate!.isBefore(currentMonth)) {
      setState(() {
        totalOnTimeHoursMonth = 0.0;
        monthlyBill = 0.0;
        _lastResetDate = currentMonth;
      });
      try {
        await _onTimeRef.set(0.0);
        await _billRef.set(0.0);
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reset monthly metrics: $e')),
        );
      }
    }
  }

  // Day/Night automatic light control
  void _startDayNightTimer() {
    _dayNightTimer?.cancel();
    _dayNightTimer = Timer.periodic(const Duration(minutes: 1), (timer) async {
      final now = DateTime.now();
      final hour = now.hour;
      bool shouldBeOn = hour >= 18 || hour < 6; // On from 6 PM to 6 AM
      if (shouldBeOn != isLightOn) {
        setState(() {
          isLightOn = shouldBeOn;
        });
        try {
          await _lightRef.set(isLightOn);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Light ${isLightOn ? "turned on" : "turned off"} automatically')),
          );
          _updateOnTimeTimer();
        } catch (e) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to update light status: $e')),
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _animationController.dispose();
    _onTimeTimer?.cancel();
    _dayNightTimer?.cancel();
    _wattageController.dispose();
    _unitCostController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Light Control')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            children: [
              AnimatedBuilder(
                animation: _animationController,
                builder: (context, _) {
                  return Container(
                    height: 200,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 0.8,
                        colors: isLightOn
                            ? [
                          _colorAnimation.value ?? Colors.yellow.shade300,
                          Colors.yellow.shade100.withOpacity(0.3),
                        ]
                            : [
                          Colors.grey.shade300,
                          Colors.grey.shade200,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isLightOn ? Colors.yellow.shade700 : Colors.grey.shade600,
                      ),
                      boxShadow: isLightOn
                          ? [
                        BoxShadow(
                          color: Colors.yellow.shade300.withOpacity(0.6),
                          blurRadius: _glowAnimation.value,
                          spreadRadius: _glowAnimation.value / 2,
                        ),
                      ]
                          : [],
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.lightbulb,
                      size: 80,
                      color: isLightOn ? Colors.yellow.shade800 : Colors.grey.shade600,
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),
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
                  trailing: Text("\${${monthlyBill.toStringAsFixed(2)}}"),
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
                        "Light Bulb Settings",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _wattageController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: "Bulb Wattage (W)",
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (value) {
                          setState(() {
                            bulbWattage = double.tryParse(value) ?? bulbWattage;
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
                title: Text(isLightOn ? "Lights ON" : "Lights OFF"),
                value: isLightOn,
                activeColor: Colors.amber,
                onChanged: (val) async {
                  setState(() {
                    isLightOn = val;
                  });
                  try {
                    await _lightRef.set(isLightOn);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Light ${isLightOn ? "turned on" : "turned off"} successfully')),
                    );
                    _updateOnTimeTimer();
                  } catch (e) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Failed to update light status: $e')),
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