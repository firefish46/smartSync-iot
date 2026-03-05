import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

class DoorPage extends StatefulWidget {
  const DoorPage({super.key});

  @override
  State<DoorPage> createState() => _DoorPageState();
}

class _DoorPageState extends State<DoorPage> with WidgetsBindingObserver {
  bool isLocked = true;
  double _sliderPosition = 0.0;
  bool _isDragging = false;
  int doorOpensToday = 0;
  DateTime? _lastDailyReset;
  bool _isWebViewInitialized = false;

  // ESP32-CAM stream URL
  static const String streamUrl = 'http://192.168.227.17';

  // Firebase Realtime Database references
  late final DatabaseReference _doorRef;
  late final DatabaseReference _doorOpensRef;

  // WebView controller for mobile
  WebViewController? _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeFirebase();
    _initializeWebView();
    _checkDailyReset();
  }

  void _initializeFirebase() {
    _doorRef = FirebaseDatabase.instance.ref('door/lockStatus');
    _doorOpensRef = FirebaseDatabase.instance.ref('door/doorOpensToday');

    _doorRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        final newStatus = snapshot.value as bool;
        if (isLocked && !newStatus) {
          setState(() {
            doorOpensToday += 1;
          });
          _updateDoorOpens();
        }
        setState(() {
          isLocked = newStatus;
          _sliderPosition = isLocked ? 0.0 : 1.0;
        });
      }
    });

    _doorOpensRef.onValue.listen((event) {
      final snapshot = event.snapshot;
      if (snapshot.exists) {
        setState(() {
          doorOpensToday = (snapshot.value as num).toInt();
        });
      }
    });
  }

  void _initializeWebView() {
    if (!kIsWeb && _controller == null) {
      _controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            onWebResourceError: (error) {
              setState(() {
                _isWebViewInitialized = false;
              });
            },
            onPageFinished: (url) {
              setState(() {
                _isWebViewInitialized = true;
              });
            },
          ),
        )
        ..loadRequest(Uri.parse(streamUrl));
    }
  }

  void _updateDoorOpens() async {
    try {
      await _doorOpensRef.set(doorOpensToday);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update door opens count: $e')),
      );
    }
  }

  void _checkDailyReset() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (_lastDailyReset == null || _lastDailyReset!.isBefore(today)) {
      setState(() {
        doorOpensToday = 0;
        _lastDailyReset = today;
      });
      try {
        await _doorOpensRef.set(0);
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reset door opens count: $e')),
        );
      }
    }
  }

  void _handleDragUpdate(DragUpdateDetails details, BoxConstraints constraints) {
    setState(() {
      _isDragging = true;
      final maxWidth = constraints.maxWidth - 60;
      final newPosition = (_sliderPosition * maxWidth + details.delta.dx) / maxWidth;
      _sliderPosition = newPosition.clamp(0.0, 1.0);
    });
  }

  void _handleDragEnd() async {
    bool newLockStatus = _sliderPosition <= 0.5;
    setState(() {
      _isDragging = false;
      if (_sliderPosition > 0.5 && isLocked) {
        isLocked = false;
        _sliderPosition = 1.0;
        doorOpensToday += 1;
      } else if (_sliderPosition <= 0.5 && !isLocked) {
        isLocked = true;
        _sliderPosition = 0.0;
      } else {
        _sliderPosition = isLocked ? 0.0 : 1.0;
      }
    });

    try {
      await _doorRef.set(isLocked);
      if (!isLocked) {
        await _doorOpensRef.set(doorOpensToday);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Door ${isLocked ? "locked" : "unlocked"} successfully')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update lock status: $e')),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !kIsWeb) {
      _controller?.reload();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Door Control')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // Camera feed
            Container(
              height: 200,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade400),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: kIsWeb
                    ? Image.network(
                  streamUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) {
                    return _buildCameraOfflineWidget();
                  },
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return const Center(child: CircularProgressIndicator());
                  },
                )
                    : _controller != null && _isWebViewInitialized
                    ? WebViewWidget(controller: _controller!)
                    : _buildCameraOfflineWidget(),
              ),
            ),
            const SizedBox(height: 20),
            // Stats
            Card(
              child: ListTile(
                leading: const Icon(Icons.history),
                title: const Text("Door Opened Today"),
                trailing: Text("$doorOpensToday times"),
              ),
            ),
            const SizedBox(height: 30),
            // Slide Lock Toggle UI
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Slide to Lock/Unlock", style: TextStyle(fontSize: 16)),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    return GestureDetector(
                      onHorizontalDragUpdate: (details) => _handleDragUpdate(details, constraints),
                      onHorizontalDragEnd: (_) => _handleDragEnd(),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        width: double.infinity,
                        height: 60,
                        decoration: BoxDecoration(
                          color: isLocked ? Colors.red.shade300 : Colors.green.shade300,
                          borderRadius: BorderRadius.circular(50),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: Text(
                                isLocked ? "Locked" : "Unlocked",
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            AnimatedPositioned(
                              duration: _isDragging
                                  ? Duration.zero
                                  : const Duration(milliseconds: 300),
                              left: _isDragging
                                  ? _sliderPosition * (constraints.maxWidth - 60)
                                  : (isLocked ? 0 : constraints.maxWidth - 60),
                              child: Container(
                                margin: const EdgeInsets.all(5),
                                width: 50,
                                height: 50,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.2),
                                      blurRadius: 5,
                                    ),
                                  ],
                                ),
                                child: Icon(
                                  isLocked ? Icons.lock : Icons.lock_open,
                                  color: isLocked ? Colors.red : Colors.green,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Widget for displaying camera offline or error state
  Widget _buildCameraOfflineWidget() {
    return Container(
      color: Colors.grey.shade200,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.videocam_off,
              size: 40,
              color: Colors.grey,
            ),
            const SizedBox(height: 10),
            const Text(
              'Camera Offline',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.grey,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 5),
            const Text(
              'Unable to connect to the camera feed. Please check the camera connection or try again later.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: () {
                if (kIsWeb) {
                  setState(() {});
                } else {
                  setState(() {
                    _isWebViewInitialized = false;
                    _controller = null;
                    _initializeWebView();
                  });
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue.shade600,
                foregroundColor: Colors.white,
              ),
              child: const Text('Retry Connection'),
            ),
          ],
        ),
      ),
    );
  }
}