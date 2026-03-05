import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'DoorPage.dart';
import 'fan_page.dart';
import 'light_page.dart';
import 'water_page.dart';
import 'firebase_options.dart';

// Initialize flutter_local_notifications
final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();

// Background message handler
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  print('Handling background message: ${message.messageId}');
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Initialize Firebase Messaging
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  // Initialize local notifications
  const AndroidInitializationSettings initializationSettingsAndroid =
  AndroidInitializationSettings('@mipmap/ic_launcher'); // Use launcher icon
  const InitializationSettings initializationSettings = InitializationSettings(
    android: initializationSettingsAndroid,
    iOS: DarwinInitializationSettings(),
  );
  await flutterLocalNotificationsPlugin.initialize(
    initializationSettings,
    onDidReceiveNotificationResponse: (NotificationResponse response) async {
      // Handle notification tap
      if (response.payload != null) {
        final Map<String, dynamic> data = jsonDecode(response.payload!);
        if (data['screen'] == 'DoorPage' && navigatorKey.currentContext != null) {
          Navigator.of(navigatorKey.currentContext!).push(
            MaterialPageRoute(builder: (_) => const DoorPage()),
          );
        }
      }
    },
  );

  // Create notification channel for Android
  const AndroidNotificationChannel channel = AndroidNotificationChannel(
    'high_importance_channel',
    'High Importance Notifications',
    description: 'This channel is used for important notifications.',
    importance: Importance.max,
  );
  await flutterLocalNotificationsPlugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);

  // Request notification permissions
  await FirebaseMessaging.instance.requestPermission();

  // Get FCM token with error handling
  try {
    String? token = await FirebaseMessaging.instance.getToken();
    if (token != null) {
      print('FCM Token: $token');
    } else {
      print('FCM Token: null');
    }
  } catch (e) {
    print('Error getting FCM token: $e');
  }

  runApp(const SmartHomeApp());
}

// Global navigator key for navigation from notification
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class SmartHomeApp extends StatelessWidget {
  const SmartHomeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Home Sync',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
        textTheme: GoogleFonts.poppinsTextTheme(),
      ),
      navigatorKey: navigatorKey,
      home: const SplashScreen(),
      routes: {
        '/DoorPage': (context) => const DoorPage(),
      },
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    );
    _animation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeIn),
    );

    _controller.forward().then((_) {
      Navigator.pushReplacement(
        context,
        PageRouteBuilder(
          pageBuilder: (_, __, ___) => const HomeDashboard(),
          transitionDuration: const Duration(milliseconds: 300),
          transitionsBuilder: (_, animation, __, child) => FadeTransition(
            opacity: animation,
            child: child,
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.blue,
      body: Center(
        child: FadeTransition(
          opacity: _animation,
          child: Image.asset(
            'assets/smart-house.png',
            width: 150,
            height: 150,
            errorBuilder: (context, error, stackTrace) => const Icon(
              Icons.home,
              size: 100,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class HomeDashboard extends StatefulWidget {
  const HomeDashboard({super.key});

  @override
  State<HomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<HomeDashboard>
    with TickerProviderStateMixin {
  double waterUsageMonth = 0.0; // Liters
  double lightUsageMonth = 0.0; // Hours
  double fanUsageMonth = 0.0; // Hours
  double waterBillMonth = 0.0; // $
  double lightBillMonth = 0.0; // $
  double fanBillMonth = 0.0; // $
  double temperature = 20.0; // °C

  late final DatabaseReference _waterUsageRef;
  late final DatabaseReference _lightUsageRef;
  late final DatabaseReference _fanUsageRef;
  late final DatabaseReference _waterBillRef;
  late final DatabaseReference _lightBillRef;
  late final DatabaseReference _fanBillRef;
  late final DatabaseReference _tempRef;

  @override
  void initState() {
    super.initState();
    _initializeFirebase();
    _setupNotifications();
  }

  void _initializeFirebase() {
    _waterUsageRef = FirebaseDatabase.instance.ref('water/totalUsageMonth');
    _lightUsageRef = FirebaseDatabase.instance.ref('light/totalOnTimeHoursMonth');
    _fanUsageRef = FirebaseDatabase.instance.ref('fan/totalOnTimeHoursMonth');
    _waterBillRef = FirebaseDatabase.instance.ref('water/monthlyBill');
    _lightBillRef = FirebaseDatabase.instance.ref('light/monthlyBill');
    _fanBillRef = FirebaseDatabase.instance.ref('fan/monthlyBill');
    _tempRef = FirebaseDatabase.instance.ref('fan/temperature');

    _waterUsageRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          waterUsageMonth = (snapshot.value as num).toDouble();
        });
      }
    });

    _lightUsageRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          lightUsageMonth = (snapshot.value as num).toDouble();
        });
      }
    });

    _fanUsageRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          fanUsageMonth = (snapshot.value as num).toDouble();
        });
      }
    });

    _waterBillRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          waterBillMonth = (snapshot.value as num).toDouble();
        });
      }
    });

    _lightBillRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          lightBillMonth = (snapshot.value as num).toDouble();
        });
      }
    });

    _fanBillRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          fanBillMonth = (snapshot.value as num).toDouble();
        });
      }
    });

    _tempRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          temperature = (snapshot.value as num).toDouble();
        });
      }
    });
  }

  void _setupNotifications() {
    // Handle foreground messages
    FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      print('Got a message in foreground: ${message.notification?.title}');
      if (message.notification != null) {
        await flutterLocalNotificationsPlugin.show(
          0,
          message.notification!.title,
          message.notification!.body,
          NotificationDetails(
            android: AndroidNotificationDetails(
              'high_importance_channel',
              'High Importance Notifications',
              channelDescription: 'This channel is used for important notifications.',
              importance: Importance.max,
              priority: Priority.high,
            ),
          ),
          payload: jsonEncode(message.data),
        );
      }
    });

    // Handle notification when app is opened from background/terminated
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      print('Notification clicked: ${message.data}');
      if (message.data['screen'] == 'DoorPage' && navigatorKey.currentContext != null) {
        Navigator.of(navigatorKey.currentContext!).push(
          MaterialPageRoute(builder: (_) => const DoorPage()),
        );
      }
    });

    // Check if app was opened from a terminated state via notification
    FirebaseMessaging.instance.getInitialMessage().then((RemoteMessage? message) {
      if (message != null && message.data['screen'] == 'DoorPage' && navigatorKey.currentContext != null) {
        Navigator.of(navigatorKey.currentContext!).push(
          MaterialPageRoute(builder: (_) => const DoorPage()),
        );
      }
    });
  }

  Widget buildControlBlock(
      BuildContext context, String title, IconData icon, Widget page) {
    final controller = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );
    final scaleAnimation = Tween<double>(begin: 1.0, end: 0.95).animate(
      CurvedAnimation(parent: controller, curve: Curves.easeInOut),
    );

    return GestureDetector(
      onTapDown: (_) {
        controller.forward();
        HapticFeedback.lightImpact();
      },
      onTapUp: (_) {
        controller.reverse();
        Navigator.push(
          context,
          PageRouteBuilder(
            pageBuilder: (_, __, ___) => page,
            transitionDuration: const Duration(milliseconds: 300),
            transitionsBuilder: (_, animation, __, child) => FadeTransition(
              opacity: animation,
              child: child,
            ),
          ),
        );
      },
      onTapCancel: () {
        controller.reverse();
      },
      child: ScaleTransition(
        scale: scaleAnimation,
        child: Card(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 4,
          margin: const EdgeInsets.all(8),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.blue.shade100, Colors.blue.shade300],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 60, color: Colors.white),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildUsageCard(String title, IconData icon, String value, String? bill) {
    return Expanded(
      child: Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 2,
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        color: Colors.grey.shade100,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Icon(icon, size: 20, color: Colors.blue),
              const SizedBox(height: 8),
              Text(
                title,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: const TextStyle(fontSize: 10, color: Colors.grey),
              ),
              if (bill != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Bill: $bill',
                  style: const TextStyle(fontSize: 10, color: Colors.green),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/smart-house.png',
              height: 40,
              errorBuilder: (context, error, stackTrace) => const Icon(
                Icons.home,
                size: 40,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 8),
            const Text(
              'Smart Home Sync',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 16),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Usage Overview',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                buildUsageCard(
                  'Water Usage',
                  Icons.water_drop,
                  '${waterUsageMonth.toStringAsFixed(1)} L',
                  '\$${waterBillMonth.toStringAsFixed(2)}',
                ),
                buildUsageCard(
                  'Light Usage',
                  Icons.lightbulb,
                  '${lightUsageMonth.toStringAsFixed(1)} hrs',
                  '\$${lightBillMonth.toStringAsFixed(2)}',
                ),
              ],
            ),
            Row(
              children: [
                buildUsageCard(
                  'Fan/AC Usage',
                  Icons.ac_unit,
                  '${fanUsageMonth.toStringAsFixed(1)} hrs',
                  '\$${fanBillMonth.toStringAsFixed(2)}',
                ),
                buildUsageCard(
                  'Temperature',
                  Icons.thermostat,
                  '${temperature.toStringAsFixed(1)} °C',
                  null,
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Controls',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: buildControlBlock(
                    context,
                    'Doors',
                    Icons.door_front_door,
                    const DoorPage(),
                  ),
                ),
                Expanded(
                  child: buildControlBlock(
                    context,
                    'Lights',
                    Icons.lightbulb,
                    const LightPage(),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: buildControlBlock(
                    context,
                    'Fan/AC',
                    Icons.ac_unit,
                    const FanPage(),
                  ),
                ),
                Expanded(
                  child: buildControlBlock(
                    context,
                    'Water',
                    Icons.water_drop,
                    const WaterPage(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    super.dispose();
  }
}