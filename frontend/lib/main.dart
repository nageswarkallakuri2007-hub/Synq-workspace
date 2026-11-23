import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/rendering.dart'; 
import 'dart:io';
import 'dart:ui';
import 'dart:math'; 
import 'src/rust/api.dart';
import 'src/rust/frb_generated.dart';
import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:open_filex/open_filex.dart';

String? rustBootError;
final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

const List<Color> userColors = [
  Color(0xFF007AFF), 
  Color(0xFF00E5FF), 
  Color(0xFFFFD60A), 
  Color(0xFFBF5AF2), 
  Color(0xFFFF375F), 
];

@pragma('vm:entry-point')
void onBackgroundStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  WidgetsFlutterBinding.ensureInitialized();
  if (service is AndroidServiceInstance) {
    service.on('setAsForeground').listen((event) => service.setAsForegroundService());
    service.on('setAsBackground').listen((event) => service.setAsBackgroundService());
  }
  service.on('stopService').listen((event) => service.stopSelf());
  Timer.periodic(const Duration(seconds: 15), (timer) async {
    if (service is AndroidServiceInstance) {
      service.setForegroundNotificationInfo(title: "Synq is Active", content: "Running securely in the background");
    }
  });
}

Future<void> initializeBackgroundService() async {
  final service = FlutterBackgroundService();
  const AndroidNotificationChannel channel = AndroidNotificationChannel('synq_foreground', 'Synq Background Service', importance: Importance.low);
  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
  if (Platform.isAndroid) {
    await flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.createNotificationChannel(channel);
  }
  await service.configure(
    androidConfiguration: AndroidConfiguration(onStart: onBackgroundStart, autoStart: true, isForegroundMode: true, notificationChannelId: 'synq_foreground', initialNotificationTitle: 'Synq', initialNotificationContent: 'Active', foregroundServiceNotificationId: 888),
    iosConfiguration: IosConfiguration(autoStart: true, onForeground: onBackgroundStart, onBackground: (ServiceInstance service) { return true; }),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try { await RustLib.init(); } catch (e) { rustBootError = e.toString(); }
  if (Platform.isAndroid || Platform.isIOS) { try { await initializeBackgroundService(); } catch (e) { debugPrint(e.toString()); } }
  if (Platform.isWindows || Platform.isMacOS) {
    try {
      await windowManager.ensureInitialized();
      WindowOptions windowOptions = const WindowOptions(
        size: Size(1000, 750), 
        center: true, 
        backgroundColor: Colors.transparent, 
        skipTaskbar: false, 
        titleBarStyle: TitleBarStyle.normal
      );
      windowManager.waitUntilReadyToShow(windowOptions, () async { 
        await windowManager.show(); 
        await windowManager.focus(); 
        await windowManager.setPreventClose(false); 
      });
    } catch (e) { debugPrint(e.toString()); }
  }
  runApp(const SynqApp());
}

class SynqApp extends StatelessWidget {
  const SynqApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Synq',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        textTheme: const TextTheme(bodyMedium: TextStyle(fontFamily: 'SF Pro Display', letterSpacing: -0.3)),
      ),
      scaffoldMessengerKey: scaffoldMessengerKey,
      home: rustBootError != null ? Scaffold(body: Center(child: Text("🚨 FAILED: $rustBootError"))) : const SynqCore(),
    );
  }
}

class Star {
  double x, y, z, pz;
  Star({required this.x, required this.y, required this.z}) : pz = z;
}

class AnimMasterStarfield extends StatefulWidget {
  final Color glowColor;
  final bool isDark;
  const AnimMasterStarfield({super.key, required this.glowColor, required this.isDark});

  @override
  State<AnimMasterStarfield> createState() => _AnimMasterStarfieldState();
}

class _AnimMasterStarfieldState extends State<AnimMasterStarfield> with SingleTickerProviderStateMixin {
  late Ticker _ticker;
  List<Star> stars = [];
  final int numStars = 250;
  final Random rnd = Random();

  @override
  void initState() {
    super.initState();
    for (int i = 0; i < numStars; i++) {
      stars.add(Star(x: rnd.nextDouble() * 2000 - 1000, y: rnd.nextDouble() * 2000 - 1000, z: rnd.nextDouble() * 1000));
    }
    _ticker = createTicker((_) => setState(() {}));
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: StarfieldPainter(stars: stars, color: widget.glowColor, isDark: widget.isDark), size: Size.infinite);
  }
}

class StarfieldPainter extends CustomPainter {
  final List<Star> stars;
  final Color color;
  final bool isDark;
  final Random rnd = Random();

  StarfieldPainter({required this.stars, required this.color, required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = isDark ? Colors.white : Colors.black87..strokeWidth = 1.0..strokeCap = StrokeCap.round;
    double cx = size.width / 2;
    double cy = size.height / 2;
    double speed = 0.15; 

    for (var star in stars) {
      star.pz = star.z;
      star.z -= speed;

      if (star.z < 1) {
        star.z = size.width;
        star.x = rnd.nextDouble() * size.width * 2 - size.width;
        star.y = rnd.nextDouble() * size.height * 2 - size.height;
        star.pz = star.z;
      }

      double sx = (star.x / star.z) * size.width + cx;
      double sy = (star.y / star.z) * size.height + cy;
      double px = (star.x / star.pz) * size.width + cx;
      double py = (star.y / star.pz) * size.height + cy;

      double depthOpacity = (1 - (star.z / size.width)).clamp(0.0, 1.0);
      paint.color = (isDark ? Colors.white : Colors.black87).withValues(alpha: depthOpacity * 0.5); 
      paint.strokeWidth = (1 - (star.z / size.width)) * 2;
      canvas.drawLine(Offset(px, py), Offset(sx, sy), paint);
    }
  }
  @override
  bool shouldRepaint(covariant StarfieldPainter oldDelegate) => true;
}

enum AppScreen { entry, hostSetup, joinSetup, chat }
enum MsgType { text, code, file, system }

class Peer {
  final String ip;
  String name;
  final Color color;
  DateTime lastHeartbeat;
  Peer({required this.ip, required this.name, required this.color, required this.lastHeartbeat});
}

class SynqMsg {
  final String id; // Unique ID for deletion sync
  final String text;
  final MsgType type;
  final String senderName;
  final Color color;
  final bool isMe;
  final bool isSystem;
  final bool isPrivate; // True if sent to specific recipients only
  final DateTime timestamp;
  SynqMsg({required this.id, required this.text, required this.type, required this.senderName, required this.color, required this.isMe, this.isSystem = false, this.isPrivate = false})
      : timestamp = DateTime.now();
}

class BouncyCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  const BouncyCard({super.key, required this.child, required this.onTap});
  @override
  State<BouncyCard> createState() => _BouncyCardState();
}

class _BouncyCardState extends State<BouncyCard> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 150));
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.85).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
  }

  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  void _onTapDown(TapDownDetails details) => _controller.forward();
  void _onTapUp(TapUpDetails details) { _controller.reverse(); widget.onTap(); }
  void _onTapCancel() => _controller.reverse();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _onTapDown,
      onTapUp: _onTapUp,
      onTapCancel: _onTapCancel,
      child: ScaleTransition(scale: _scaleAnimation, child: widget.child),
    );
  }
}

class RadarButton extends StatefulWidget {
  final bool isScanning;
  final VoidCallback onTap;
  final Color color;
  final String text;
  final Color textColor;
  
  const RadarButton({super.key, required this.isScanning, required this.onTap, required this.color, required this.text, required this.textColor});
  @override
  State<RadarButton> createState() => _RadarButtonState();
}

class _RadarButtonState extends State<RadarButton> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  
  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 2));
    if (widget.isScanning) { _ctrl.repeat(); }
  }
  
  @override
  void didUpdateWidget(RadarButton old) {
    super.didUpdateWidget(old);
    if (widget.isScanning && !old.isScanning) { _ctrl.repeat(); }
    else if (!widget.isScanning && old.isScanning) { _ctrl.stop(); _ctrl.reset(); }
  }
  
  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return BouncyCard(
      onTap: widget.isScanning ? () {} : widget.onTap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (widget.isScanning)
            AnimatedBuilder(
              animation: _ctrl,
              builder: (c, _) => Transform.scale(
                scale: 1.0 + (_ctrl.value * 0.5),
                child: Opacity(
                  opacity: 1.0 - _ctrl.value,
                  child: Container(height: 60, decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(30))),
                ),
              ),
            ),
          Container(
            width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 24),
            decoration: BoxDecoration(color: widget.isScanning ? widget.color.withValues(alpha: 0.3) : widget.color, borderRadius: BorderRadius.circular(24)),
            child: Text(widget.isScanning ? "Scanning..." : widget.text, textAlign: TextAlign.center, style: TextStyle(color: widget.isScanning ? widget.textColor.withValues(alpha: 0.5) : widget.textColor, fontSize: 18, fontWeight: FontWeight.w900)),
          )
        ]
      )
    );
  }
}

class ParallaxActionCard extends StatefulWidget {
  final String title;
  final IconData icon;
  final Color color;
  final bool isMobile;
  final Color panelColor;
  final Color textColor;
  final VoidCallback onTap;

  const ParallaxActionCard({super.key, required this.title, required this.icon, required this.color, required this.isMobile, required this.panelColor, required this.textColor, required this.onTap});

  @override
  State<ParallaxActionCard> createState() => _ParallaxActionCardState();
}

class _ParallaxActionCardState extends State<ParallaxActionCard> with SingleTickerProviderStateMixin {
  late AnimationController _anim;
  double rx = 0.0;
  double ry = 0.0;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 150));
  }
  
  @override
  void dispose() { _anim.dispose(); super.dispose(); }

  void _updateTilt(Offset pos, Size size) {
    setState(() {
      rx = (pos.dy - size.height / 2) / (size.height / 2) * -0.1;
      ry = (pos.dx - size.width / 2) / (size.width / 2) * 0.1;
    });
  }

  void _resetTilt() => setState(() { rx = 0.0; ry = 0.0; });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onHover: (e) {
        if (context.size != null) _updateTilt(e.localPosition, context.size!);
      },
      onExit: (e) => _resetTilt(),
      child: GestureDetector(
        onPanUpdate: (d) {
          if (context.size != null) _updateTilt(d.localPosition, context.size!);
        },
        onPanEnd: (_) => _resetTilt(),
        onTapDown: (_) => _anim.forward(),
        onTapUp: (_) { _anim.reverse(); _resetTilt(); widget.onTap(); },
        onTapCancel: () { _anim.reverse(); _resetTilt(); },
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.0, end: 0.92).animate(_anim),
          child: Transform(
            transform: Matrix4.identity()..setEntry(3, 2, 0.001)..rotateX(rx)..rotateY(ry),
            alignment: Alignment.center,
            child: Container(
              width: widget.isMobile ? double.infinity : 220,
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
              decoration: BoxDecoration(
                color: widget.panelColor.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: widget.color.withValues(alpha: 0.3), width: 1.5),
                boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.1), blurRadius: 30, spreadRadius: -5)],
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [widget.color.withValues(alpha: 0.15), widget.color.withValues(alpha: 0.0)]),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, size: 56, color: widget.color),
                  const SizedBox(height: 20),
                  Text(widget.title, textAlign: TextAlign.center, style: TextStyle(color: widget.textColor, fontSize: 20, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MagnifyingScrubBar extends StatefulWidget {
  final List<String>? labels;
  final List<IconData>? icons;
  final List<Color>? specificColors;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final Color accentColor;
  final double itemWidth;
  final double height;
  final bool isDark;

  const MagnifyingScrubBar({
    super.key,
    this.labels,
    this.icons,
    this.specificColors,
    required this.selectedIndex,
    required this.onSelect,
    required this.accentColor,
    this.itemWidth = 60.0,
    this.height = 40.0,
    required this.isDark,
  });

  @override
  State<MagnifyingScrubBar> createState() => _MagnifyingScrubBarState();
}

class _MagnifyingScrubBarState extends State<MagnifyingScrubBar> {
  int? _hoveredIndex;
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    int count = widget.labels?.length ?? widget.icons!.length;
    double totalWidth = count * widget.itemWidth;
    Color glassBg = widget.isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.05);
    Color glassBorder = widget.isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.1);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (d) => _updateHover(d.localPosition, totalWidth, count, false),
      onPanUpdate: (d) => _updateHover(d.localPosition, totalWidth, count, false),
      onPanEnd: (d) {
        if (_hoveredIndex != null) { widget.onSelect(_hoveredIndex!); }
        setState(() { _isDragging = false; _hoveredIndex = null; });
      },
      onTapDown: (d) => _updateHover(d.localPosition, totalWidth, count, false),
      onTapUp: (d) {
        int index = ((d.localPosition.dx - 4) / widget.itemWidth).floor().clamp(0, count - 1);
        widget.onSelect(index);
        setState(() { _isDragging = false; _hoveredIndex = null; });
      },
      onTapCancel: () => setState(() { _isDragging = false; _hoveredIndex = null; }),
      child: Container(
        width: totalWidth + 12, 
        height: widget.height + 8,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: glassBg,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: glassBorder, width: 1.0),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 16, offset: const Offset(0, 4))],
        ),
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              left: widget.selectedIndex >= 0 ? widget.selectedIndex * widget.itemWidth : -widget.itemWidth,
              top: 0, bottom: 0,
              width: widget.itemWidth,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: widget.selectedIndex >= 0 ? 1.0 : 0.0,
                child: Container(
                  decoration: BoxDecoration(
                    color: (widget.specificColors != null && widget.selectedIndex >= 0 ? widget.specificColors![widget.selectedIndex] : widget.accentColor).withValues(alpha: 0.2), 
                    borderRadius: BorderRadius.circular(20)
                  ),
                ),
              ),
            ),
            if (_isDragging && _hoveredIndex != null)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                left: _hoveredIndex! * widget.itemWidth,
                top: 0, bottom: 0,
                width: widget.itemWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: widget.isDark ? Colors.white.withValues(alpha: 0.15) : Colors.black.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [BoxShadow(color: (widget.specificColors != null ? widget.specificColors![_hoveredIndex!] : widget.accentColor).withValues(alpha: 0.2), blurRadius: 10)]
                  ),
                ),
              ),
            Row(
              children: List.generate(count, (i) {
                bool isHovered = i == _hoveredIndex;
                bool isSelected = i == widget.selectedIndex;
                double scale = isHovered ? 1.35 : (isSelected ? 1.05 : 1.0);
                Color activeColor = widget.specificColors != null ? widget.specificColors![i] : widget.accentColor;
                Color inactiveColor = widget.isDark ? Colors.white54 : Colors.black54;
                Color itemColor = isHovered || isSelected ? activeColor : inactiveColor;

                return SizedBox(
                  width: widget.itemWidth,
                  child: Center(
                    child: AnimatedScale(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutBack,
                      scale: scale,
                      child: widget.labels != null
                          ? Text(widget.labels![i], style: TextStyle(color: itemColor, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1))
                          : Icon(widget.icons![i], color: itemColor, size: 22),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  void _updateHover(Offset pos, double totalWidth, int count, bool executeAction) {
    int index = ((pos.dx - 4) / widget.itemWidth).floor().clamp(0, count - 1);
    if (executeAction) {
      widget.onSelect(index);
      setState(() { _isDragging = false; _hoveredIndex = null; });
    } else {
      setState(() { _isDragging = true; _hoveredIndex = index; });
    }
  }
}

class SynqCore extends StatefulWidget {
  const SynqCore({super.key});
  @override
  State<SynqCore> createState() => _SynqCoreState();
}

class _SynqCoreState extends State<SynqCore> with WidgetsBindingObserver, WindowListener, TrayListener {
  AppScreen _currentScreen = AppScreen.entry;

  String _myIp = "";
  String _myDeviceName = "My Device";
  Color _myColor = userColors[0];
  String _saveDirectory = "";
  bool _isDarkMode = true;

  bool _isHost = false;
  String _sessionName = "";
  String _hostName = "";
  String _sessionOtp = "".toString();

  bool _isJoining = false;

  int _sessionSecondsRemaining = 3600;
  Timer? _sessionTimer;
  Timer? _eventTimer;
  Timer? _heartbeatTimer;

  bool _isScanning = false;
  bool _isTransferring = false;
  double _transferProgress = 0.0;
  String _transferState = "";
  String _transferFileName = "";
  final bool _isCancelled = false;
  bool _isDragging = false;
  bool _isPickingFile = false;

  bool _isScrolledUp = false;

  // Android clipboard auto-save setting
  bool _autoSaveClipboard = true;

  MsgType _selectedInputType = MsgType.text;
  MsgType? _currentFilter;

  final Map<String, Peer> _peers = {};
  final Set<String> _blockedIps = {};
  final List<SynqMsg> _messages = [];

  String _lastClipboardText = "";

  // Recipient selection for private messages
  final Set<String> _selectedRecipients = {}; // Peer IPs selected as recipients

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _sessionNameCtrl = TextEditingController();
  final TextEditingController _joinPinCtrl = TextEditingController();
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  
  late final FocusNode _msgFocusNode;
  late final FocusNode _otpFocusNode;

  static const MethodChannel _mediaChannel = MethodChannel('com.surya.synq/media');

  Color get _bg => _isDarkMode ? const Color(0xFF030305) : const Color(0xFFE5E5EA);
  Color get _panel => _isDarkMode ? const Color(0xFF11111A) : const Color(0xFFFFFFFF);
  Color get _text1 => _isDarkMode ? Colors.white : Colors.black87;
  Color get _text2 => _isDarkMode ? const Color(0xFF8E8E9F) : const Color(0xFF8E8E93);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this); 
    
    _otpFocusNode = FocusNode();
    _msgCtrl.addListener(() { setState(() {}); });

    _msgFocusNode = FocusNode(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.enter) {
          if (HardwareKeyboard.instance.isShiftPressed) {
            return KeyEventResult.ignored; 
          } else {
            _handleSendText();
            return KeyEventResult.handled; 
          }
        }
        return KeyEventResult.ignored;
      },
    );

    if (Platform.isWindows || Platform.isMacOS) { try { windowManager.addListener(this); trayManager.addListener(this); } catch (e) { debugPrint(e.toString()); } }
    _safeBootSequence();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkClipboardForDraft();
    }
  }

  Future<void> _safeBootSequence() async {
    if (Platform.isAndroid || Platform.isIOS) {
      await [Permission.notification, Permission.manageExternalStorage, Permission.storage, Permission.location, Permission.ignoreBatteryOptimizations].request();
    }
    final prefs = await SharedPreferences.getInstance();
    _myDeviceName = prefs.getString('custom_device_name') ?? (Platform.isAndroid ? "Mobile Node" : "Desktop Node");
    _isDarkMode = prefs.getBool('is_dark_mode') ?? true;
    _autoSaveClipboard = prefs.getBool('auto_save_clipboard') ?? true;
    _nameCtrl.text = _myDeviceName;
    await _bootRustEngine();

    Future.delayed(const Duration(seconds: 4), _startAutoDiscovery);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this); 
    if (Platform.isWindows || Platform.isMacOS) { 
      try { windowManager.removeListener(this); trayManager.removeListener(this); } catch (e) { debugPrint(e.toString()); } 
    }
    _sessionTimer?.cancel(); _eventTimer?.cancel(); _heartbeatTimer?.cancel(); 
    _msgCtrl.dispose(); _scrollCtrl.dispose(); _joinPinCtrl.dispose(); _msgFocusNode.dispose(); _otpFocusNode.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(0.0, duration: const Duration(milliseconds: 300), curve: Curves.easeOutBack);
      }
    });
  }

  Future<void> _checkClipboardForDraft() async {
    if (_currentScreen != AppScreen.chat) { return; }
    try {
      ClipboardData? clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
      String currentClipboard = (clipboardData?.text ?? "").trim();
      
      if (currentClipboard.isNotEmpty && currentClipboard != _lastClipboardText) {
        _lastClipboardText = currentClipboard;
        
        if (currentClipboard.length > 50000) {
          _showMinimalAlert("⚠️ Copied text is too massive for draft.\nSend as a file instead.");
          return;
        }
        
        if (mounted && _msgCtrl.text.isEmpty) {
          Future.microtask(() {
            setState(() { _msgCtrl.text = currentClipboard; });
            _showMinimalAlert("📋 Draft loaded from clipboard");
          });
        }
      }
    } catch (e) { debugPrint("Clipboard draft error: $e"); }
  }

  void _closeAllDialogs() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _pickSaveDirectory() async {
    if (!Platform.isWindows && !Platform.isMacOS) { return; }
    if (_isPickingFile) { return; }
    _isPickingFile = true; 
    try {
      // ignore: deprecated_member_use
      String? selectedDirectory = await FilePicker.getDirectoryPath();
      if (selectedDirectory != null) {
        if (await FileSystemEntity.isFile(selectedDirectory)) {
          selectedDirectory = File(selectedDirectory).parent.path;
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('custom_save_path', selectedDirectory);
        if (mounted) { setState(() => _saveDirectory = selectedDirectory!); }
        _showMinimalAlert("📁 Windows save folder updated.");
      }
    } catch (e) { debugPrint("File Dialog Error: $e"); } 
    finally { _isPickingFile = false; }
  }

  Widget liquidGlassMorphism({required Widget child, double radius = 32, double opacity = 0.05, Color? glowColor}) {
    Color baseColor = _isDarkMode ? Colors.white : Colors.black;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          if (glowColor != null) BoxShadow(color: glowColor.withValues(alpha: 0.1), blurRadius: 20, spreadRadius: -2),
          BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 20, offset: const Offset(0, 8))
        ], 
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            decoration: BoxDecoration(
              color: baseColor.withValues(alpha: opacity), 
              borderRadius: BorderRadius.circular(radius), 
              border: Border.all(color: baseColor.withValues(alpha: _isDarkMode ? 0.1 : 0.05), width: 1.0), 
              gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: [baseColor.withValues(alpha: 0.15), baseColor.withValues(alpha: 0.0)],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  void _showMinimalAlert(String text) {
    if (!mounted) { return; }
    scaffoldMessengerKey.currentState?.hideCurrentSnackBar(); 
    scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
      backgroundColor: Colors.transparent, elevation: 0, behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.only(bottom: 120, left: 24, right: 24), 
      content: liquidGlassMorphism(radius: 100, opacity: 0.15, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12), child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: _text1, fontWeight: FontWeight.bold)))),
    ));
  }

  void _showSpatialAlert(String message, Color glowColor, IconData icon) {
    if (!mounted) { return; }
    _closeAllDialogs(); 
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Center(
        child: Material(
          color: Colors.transparent,
          child: liquidGlassMorphism(
            radius: 36, opacity: 0.1, glowColor: glowColor,
            child: Container(
              width: 320, padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: glowColor, size: 56),
                  const SizedBox(height: 24),
                  Text(message, textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 16, fontWeight: FontWeight.w600, height: 1.4)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showContextMenu(Offset position, SynqMsg msg) {
    _closeAllDialogs();
    showDialog(
      context: context,
      barrierColor: Colors.transparent,
      builder: (ctx) {
        double screenWidth = MediaQuery.of(ctx).size.width;
        double screenHeight = MediaQuery.of(ctx).size.height;
        double left = position.dx;
        double top = position.dy;

        if (left > screenWidth - 120) { left = screenWidth - 120; }
        if (top > screenHeight - 60) { top = screenHeight - 60; }
        if (left < 10) { left = 10; }
        if (top < 10) { top = 10; }

        final canDelete = msg.isMe && !msg.isSystem;

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: Material(
                color: Colors.transparent,
                child: liquidGlassMorphism(
                  radius: 20,
                  opacity: 0.25,
                  glowColor: _myColor,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BouncyCard(
                          onTap: () async {
                            Navigator.pop(ctx);
                            await Clipboard.setData(ClipboardData(text: msg.text));
                            HapticFeedback.lightImpact();
                            _showMinimalAlert("✅ Copied to clipboard");
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.copy_rounded, color: _text1, size: 18),
                                const SizedBox(width: 8),
                                Text("Copy", style: TextStyle(color: _text1, fontWeight: FontWeight.w800, fontSize: 14)),
                              ],
                            ),
                          ),
                        ),
                        if (canDelete)
                          BouncyCard(
                            onTap: () async {
                              Navigator.pop(ctx);
                              // Send delete command to recipients
                              final payload = await encryptText(plaintext: "MSG_DEL|$_myIp|${msg.id}");
                              for (String ip in _peers.keys) {
                                await sendPing(ip: ip, port: 4444, payload: payload);
                              }
                              // Remove locally
                              setState(() {
                                _messages.removeWhere((m) => m.id == msg.id);
                              });
                              _showMinimalAlert("🗑️ Message deleted for everyone");
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.delete_rounded, color: Colors.red[400], size: 18),
                                  const SizedBox(width: 8),
                                  Text("Delete for Everyone", style: TextStyle(color: Colors.red[400], fontWeight: FontWeight.w800, fontSize: 14)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showExitConfirmation() {
    _closeAllDialogs();
    showDialog(
      context: context,
      barrierDismissible: false, 
      builder: (ctx) => PopScope(
        canPop: false,
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: liquidGlassMorphism(
              radius: 32, opacity: 0.15, glowColor: const Color(0xFFFF3366),
              child: Container(
                width: 320, padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.power_settings_new_rounded, color: Color(0xFFFF3366), size: 56),
                    const SizedBox(height: 24),
                    Text(_isHost ? "End Session?" : "Leave Session?", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 20, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 12),
                    Text(_isHost ? "This will disconnect all users." : "You will disconnect from this room.", textAlign: TextAlign.center, style: TextStyle(color: _text2, fontSize: 14)),
                    const SizedBox(height: 32),
                    Row(
                      children: [
                        Expanded(
                          child: BouncyCard(
                            onTap: () => Navigator.pop(ctx),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              decoration: BoxDecoration(color: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)),
                              child: Text("Cancel", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 14, fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: BouncyCard(
                            onTap: () async {
                              Navigator.pop(ctx);
                              if (_isHost) {
                                for (String ip in _peers.keys) {
                                  try { await sendPing(ip: ip, port: 4444, payload: await encryptText(plaintext: "CMD|END_SESSION|$_myIp")); } catch (e) { debugPrint("End Session Error: $e"); }
                                }
                                _gracefulDisconnect("You ended the session.");
                              } else {
                                for (String ip in _peers.keys) {
                                  try { await sendPing(ip: ip, port: 4444, payload: await encryptText(plaintext: "CMD|LEAVE|$_myIp")); } catch (e) { debugPrint("Leave Session Error: $e"); }
                                }
                                _gracefulDisconnect("You left the session.");
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              decoration: BoxDecoration(color: const Color(0xFFFF3366), borderRadius: BorderRadius.circular(16)),
                              child: const Text("Confirm", textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                      ],
                    )
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showExtendSessionDialog() {
    _closeAllDialogs();
    showDialog(
      context: context,
      barrierDismissible: false, 
      builder: (ctx) => PopScope(
        canPop: false,
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: liquidGlassMorphism(
              radius: 32, opacity: 0.15, glowColor: const Color(0xFFFF9F0A),
              child: Container(
                width: 320, padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.timer_rounded, color: Color(0xFFFF9F0A), size: 56),
                    const SizedBox(height: 24),
                    Text("Session Time Up", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 20, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 12),
                    Text("Do you want to extend the session by 10 minutes or end it now?", textAlign: TextAlign.center, style: TextStyle(color: _text2, fontSize: 14)),
                    const SizedBox(height: 32),
                    Row(
                      children: [
                        Expanded(
                          child: BouncyCard(
                            onTap: () async {
                              Navigator.pop(ctx);
                              for (String ip in _peers.keys) {
                                try { await sendPing(ip: ip, port: 4444, payload: await encryptText(plaintext: "CMD|END_SESSION|$_myIp")); } catch (e) { debugPrint("End Session Error: $e"); }
                              }
                              _gracefulDisconnect("You ended the session.");
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              decoration: BoxDecoration(color: const Color(0xFFFF3366).withValues(alpha: 0.2), borderRadius: BorderRadius.circular(16)),
                              child: const Text("End Now", textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFFF3366), fontSize: 14, fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: BouncyCard(
                            onTap: () async {
                              Navigator.pop(ctx);
                              setState(() { _sessionSecondsRemaining += 600; });
                              for (String ip in _peers.keys) {
                                try { await sendPing(ip: ip, port: 4444, payload: await encryptText(plaintext: "CMD|EXTEND|$_myIp|600")); } catch (e) { debugPrint("Extend Session Error: $e"); }
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              decoration: BoxDecoration(color: const Color(0xFFFF9F0A), borderRadius: BorderRadius.circular(16)),
                              child: const Text("+10 Mins", textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900)),
                            ),
                          ),
                        ),
                      ],
                    )
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showKickDialog(Peer peer) {
    _closeAllDialogs();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => liquidGlassMorphism(
        radius: 40, opacity: 0.15, glowColor: peer.color,
        child: Container(
          padding: const EdgeInsets.fromLTRB(32, 40, 32, 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildAvatar(name: peer.name, color: peer.color, isHost: false, size: 80),
              const SizedBox(height: 20),
              Text(peer.name, style: TextStyle(color: _text1, fontSize: 24, fontWeight: FontWeight.w900)),
              const SizedBox(height: 40),
              BouncyCard(
                onTap: () async {
                  Navigator.pop(ctx);
                  await sendPing(ip: peer.ip, port: 4444, payload: await encryptText(plaintext: "CMD|KICK|$_myIp"));
                  setState(() { _addSystemMessage("${peer.name} was removed."); _peers.remove(peer.ip); });
                },
                child: Container(
                  width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(color: const Color(0xFFFF3366), borderRadius: BorderRadius.circular(16)),
                  child: const Text("Kick from Session", textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(height: 12),
              BouncyCard(
                onTap: () async {
                  Navigator.pop(ctx);
                  _blockedIps.add(peer.ip);
                  await sendPing(ip: peer.ip, port: 4444, payload: await encryptText(plaintext: "CMD|BLOCK|$_myIp"));
                  setState(() { _addSystemMessage("${peer.name} was blocked."); _peers.remove(peer.ip); });
                },
                child: Container(
                  width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.5), border: Border.all(color: Colors.red[900]!, width: 2), borderRadius: BorderRadius.circular(16)),
                  child: Text("Block Permanently", textAlign: TextAlign.center, style: TextStyle(color: Colors.red[400], fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showUsersBubble() {
    _closeAllDialogs();
    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      builder: (ctx) => Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.only(top: 80, right: 20),
          child: Material(
            color: Colors.transparent,
            child: liquidGlassMorphism(
              radius: 24, opacity: 0.15,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text("Active Peers", style: TextStyle(color: _text2, fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    _buildParticipantList(compact: false),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showOtpBubble() {
    _closeAllDialogs();
    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      builder: (ctx) => Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.only(top: 80, right: 20),
          child: Material(
            color: Colors.transparent,
            child: liquidGlassMorphism(
              radius: 24, opacity: 0.15,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text("Session OTP", style: TextStyle(color: _text2, fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(_sessionOtp, style: TextStyle(color: userColors[0], fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 4)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showInitialDialogs() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (Platform.isWindows || Platform.isMacOS) {
        _closeAllDialogs();
        showDialog(context: context, builder: (ctx) => Center(
          child: Material(
            color: Colors.transparent,
            child: liquidGlassMorphism(
              radius: 32, opacity: 0.1, glowColor: userColors[0],
              child: Container(
                width: 340, padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.folder_open_rounded, color: _text1, size: 56),
                    const SizedBox(height: 24),
                    Text("Save Location", style: TextStyle(color: _text1, fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Text("Where should received files be saved?", textAlign: TextAlign.center, style: TextStyle(color: _text2, fontSize: 14)),
                    const SizedBox(height: 32),
                    BouncyCard(
                      onTap: () { 
                        Navigator.pop(ctx); 
                        Future.delayed(const Duration(milliseconds: 300), () => _pickSaveDirectory()); 
                      },
                      child: Container(
                        width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 16),
                        decoration: BoxDecoration(color: userColors[0], borderRadius: BorderRadius.circular(16)),
                        child: const Text("Choose Folder", textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 16)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ));
      } else {
        _showMinimalAlert("Files will be saved to Downloads.");
      }
    });
  }

  Widget _buildAvatar({required String name, required Color color, required bool isHost, double size = 32}) {
    String initials = name.isNotEmpty ? name.substring(0, 1).toUpperCase() : "?";
    return Tooltip(
      message: name,
      child: Container(
        width: size, height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: 0.1),
          border: Border.all(color: color.withValues(alpha: 0.5), width: 1.5), 
        ),
        child: Center(
          child: Text(initials, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: size * 0.45)),
        ),
      ),
    );
  }

  Widget _buildParticipantList({required bool compact}) {
    List<Widget> avatars = [];
    avatars.add(BouncyCard(onTap: (){}, child: _buildAvatar(name: _myDeviceName, color: _myColor, isHost: _isHost)));
    
    _peers.forEach((ip, peer) {
      avatars.add(
        BouncyCard(
          onTap: () { if (_isHost) { _showKickDialog(peer); } },
          child: _buildAvatar(name: peer.name, color: peer.color, isHost: (!_isHost && peer.name == _hostName))
        )
      );
    });

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Row(children: avatars.map((a) => Padding(padding: const EdgeInsets.only(right: 8), child: a)).toList()),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.05), borderRadius: BorderRadius.circular(16), border: Border.all(color: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.1), width: 1)),
          child: Text("${_peers.length + 1}/5", style: TextStyle(color: _text1, fontSize: 12, fontWeight: FontWeight.w800)),
        )
      ],
    );
  }

  void _submitHostAction() {
    if (_sessionNameCtrl.text.trim().isNotEmpty) {
      FocusScope.of(context).unfocus();
      setState(() {
        _sessionName = _sessionNameCtrl.text.trim();
        _hostName = _myDeviceName;
        _currentScreen = AppScreen.chat;
        _sessionSecondsRemaining = 3600;
      });
      _startTimers();
      _showInitialDialogs();
      Future.delayed(const Duration(milliseconds: 500), _checkClipboardForDraft);
      Future.delayed(const Duration(milliseconds: 800), _showQrDialog);
    } else {
      _showMinimalAlert("⚠️ Please enter a session name");
    }
  }

  void _showQrDialog() {
    if (!_isHost || _myIp.isEmpty) return;

    // QR payload: synq://join?ip=X.X.X.X&port=4444&otp=123456&name=SessionName
    final qrData = 'synq://join?ip=$_myIp&port=4444&otp=$_sessionOtp&name=${Uri.encodeComponent(_sessionName)}';

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Center(
        child: Material(
          color: Colors.transparent,
          child: liquidGlassMorphism(
            radius: 36, opacity: 0.1, glowColor: userColors[0],
            child: Container(
              width: 360, padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.qr_code_rounded, color: userColors[0], size: 56),
                  const SizedBox(height: 24),
                  Text("Scan to Join", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 20, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  Text("Share this QR code with nearby devices", textAlign: TextAlign.center, style: TextStyle(color: _text2, fontSize: 14)),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: QrImageView(
                      data: qrData,
                      version: QrVersions.auto,
                      size: 220.0,
                      backgroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text("OTP: $_sessionOtp", style: TextStyle(color: userColors[0], fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 4)),
                  const SizedBox(height: 8),
                  Text("IP: $_myIp : 4444", style: TextStyle(color: _text2, fontSize: 12, fontFamily: 'monospace')),
                  const SizedBox(height: 24),
                  BouncyCard(
                    onTap: () => Navigator.pop(ctx),
                    child: Container(
                      width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(color: userColors[0], borderRadius: BorderRadius.circular(16)),
                      child: const Text("Got it", textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w900)),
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

  Future<void> _bootRustEngine() async {
    try {
      await getEngineStatus();
      await startServer(port: 4444);
      _eventTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) async {
        final events = await checkNetworkEvents();
        for (var event in events) {
          if (event.startsWith("PROGRESS|")) {
            var parts = event.split("|");
            if (parts.length >= 5) {
              String type = parts[1]; double current = double.tryParse(parts[3]) ?? 0.0; double total = double.tryParse(parts[4]) ?? 1.0;
              if (mounted && total > 0) {
                setState(() {
                  if (current >= total) { _isTransferring = false; _transferProgress = 0.0; } 
                  else { _isTransferring = true; _transferState = type == "SEND" ? "📤 Sending" : "📥 Receiving"; _transferFileName = parts[2]; _transferProgress = current / total; }
                });
              }
            }
            continue; 
          }

          if (event.startsWith("💬 Text received: ")) {
            String cleanText = event.substring("💬 Text received: ".length).trim();
            var parts = cleanText.split("|");
            if (parts.isEmpty) { continue; }

            if (parts[0] == "SYNQ_OTP") {
              if (parts.length >= 4 && _isHost && _currentScreen == AppScreen.chat) {
                if (_blockedIps.contains(parts[1])) {
                   final rej = await encryptText(plaintext: "SYNQ_OTP_ACK|$_myIp|BLOCKED"); 
                   await sendPing(ip: parts[1], port: 4444, payload: rej);
                   return;
                }
                
                if (parts[2] == _sessionOtp) {
                  if (_peers.length < 4 && !_peers.containsKey(parts[1])) {
                    int newIndex = _peers.length + 1;
                    Color assigned = userColors[newIndex];
                    String joinerName = parts[3];
                    
                    setState(() { _peers[parts[1]] = Peer(ip: parts[1], name: joinerName, color: assigned, lastHeartbeat: DateTime.now()); });
                    
                    final ack = await encryptText(plaintext: "SYNQ_OTP_ACK|$_myIp|SUCCESS|$_sessionName|$_myDeviceName|$newIndex|$_sessionSecondsRemaining"); 
                    await sendPing(ip: parts[1], port: 4444, payload: ack);
                    _addSystemMessage("$joinerName joined the session.");
                  }
                } else { 
                  final rej = await encryptText(plaintext: "SYNQ_OTP_ACK|$_myIp|FAIL"); 
                  await sendPing(ip: parts[1], port: 4444, payload: rej); 
                }
              }
            } else if (parts[0] == "SYNQ_OTP_ACK") {
              if (_currentScreen == AppScreen.joinSetup) {
                if (parts[2] == "SUCCESS" && parts.length >= 7) {
                  scaffoldMessengerKey.currentState?.hideCurrentSnackBar(); 
                  _sessionName = parts[3]; 
                  _hostName = parts[4];
                  int assignedColorIndex = int.tryParse(parts[5]) ?? 1;
                  int syncedTime = int.tryParse(parts[6]) ?? 3600;
                  
                  setState(() { 
                    _peers[parts[1]] = Peer(ip: parts[1], name: _hostName, color: userColors[0], lastHeartbeat: DateTime.now()); 
                    _myColor = userColors[assignedColorIndex]; 
                    _sessionSecondsRemaining = syncedTime;
                    _currentScreen = AppScreen.chat; 
                    _isJoining = false;
                  });
                  
                  _startTimers(); 
                  _showInitialDialogs();
                  Future.delayed(const Duration(milliseconds: 500), _checkClipboardForDraft);
                } else if (parts[2] == "BLOCKED") {
                  _showMinimalAlert("🚫 You have been blocked by the host.");
                  setState(() => _isJoining = false);
                }
              }
            } else if (parts[0] == "CMD") {
              if (parts[1] == "KICK" && !_isHost) {
                _gracefulDisconnect("You have been removed from the session.");
              } else if (parts[1] == "BLOCK" && !_isHost) {
                _gracefulDisconnect("You have been permanently blocked from this session.");
              } else if (parts[1] == "END_SESSION" && !_isHost) {
                _gracefulDisconnect("The host has ended the session.");
              } else if (parts[1] == "LEAVE" && _isHost) {
                 String senderIp = parts[2];
                 if (_peers.containsKey(senderIp)) {
                    _addSystemMessage("${_peers[senderIp]!.name} left the session.");
                    setState(() { _peers.remove(senderIp); });
                 }
              } else if (parts[1] == "PING") {
                if (parts.length >= 4) {
                   String senderIp = parts[2];
                   if (_peers.containsKey(senderIp)) { setState(() { _peers[senderIp]!.name = parts[3]; _peers[senderIp]!.lastHeartbeat = DateTime.now(); }); }
                }
              } else if (parts[1] == "EXTEND" && parts.length >= 4) {
                int addedTime = int.tryParse(parts[3]) ?? 600;
                setState(() { _sessionSecondsRemaining += addedTime; });
                _showMinimalAlert("⏳ Host extended the session by 10 minutes.");
              }
            } else if (parts[0] == "MSG") {
              // Format: MSG|TYPE|SENDER_IP|RECIPIENT_IPS|MSG_ID|CONTENT
              if (parts.length >= 6) {
                MsgType t = parts[1] == "CODE" ? MsgType.code : MsgType.text;
                String senderIp = parts[2];
                String recipientList = parts[3];
                String msgId = parts[4];
                String contentStr = parts.sublist(5).join("|");
                Peer? p = _peers[senderIp];

                if (p != null) {
                  // Check if this message is for us
                  bool isForMe = recipientList == "ALL" || recipientList.split(",").contains(_myIp);
                  bool isPrivate = recipientList != "ALL";

                  if (isForMe) {
                    setState(() {
                      _messages.add(SynqMsg(
                        id: msgId,
                        text: contentStr,
                        type: t,
                        senderName: p.name,
                        color: p.color,
                        isMe: false,
                        isPrivate: isPrivate,
                      ));
                    });
                    _scrollToBottom();

                    // Auto-save to clipboard on this platform if enabled
                    if (_autoSaveClipboard && (t == MsgType.text || t == MsgType.code)) {
                      try {
                        await Clipboard.setData(ClipboardData(text: contentStr));
                      } catch (e) {
                        debugPrint("Auto-clipboard save error: $e");
                      }
                    }
                  }
                }
              }
            } else if (parts[0] == "MSG_DEL") {
              // Format: MSG_DEL|SENDER_IP|MSG_ID
              if (parts.length >= 3) {
                String senderIp = parts[1];
                String msgId = parts[2];
                setState(() {
                  _messages.removeWhere((m) => m.id == msgId && !m.isMe);
                });
                _scrollToBottom();
              }
            }
          }
          
          if (event.startsWith("✅ FILE_COMPLETE|")) {
            var parts = event.split("|"); if (parts.length < 3) { continue; }
            String fileName = parts[1]; String tempPath = parts[2];
            String actualFileName = fileName.contains("/") ? fileName.substring(fileName.lastIndexOf("/") + 1) : fileName;
            String subFolderString = fileName.contains("/") ? "/${fileName.substring(0, fileName.lastIndexOf("/"))}" : "";

            String senderN = "Peer";
            Color senderC = Colors.white;
            if (_peers.length == 1) {
              senderN = _peers.values.first.name;
              senderC = _peers.values.first.color;
            }

            try {
              File tempFile = File(tempPath);
              if (Platform.isAndroid) {
                await _mediaChannel.invokeMethod('saveToDownloads', {'tempPath': tempPath, 'fileName': actualFileName, 'subFolder': subFolderString });
              } else {
                Directory? d;
                try { d = await getDownloadsDirectory(); } catch(e) { debugPrint("Dir error: $e"); }
                String targetDir = _saveDirectory.isEmpty ? (d?.path ?? Directory.current.path) : _saveDirectory;
                String finalTargetDir = targetDir + subFolderString.replaceAll("/", Platform.pathSeparator);
                Directory(finalTargetDir).createSync(recursive: true);
                String finalPath = '$finalTargetDir${Platform.pathSeparator}$actualFileName';
                await tempFile.copy(finalPath); await tempFile.delete(); 
              }
            } catch (e) { 
              debugPrint("File Saving Error: ${e.toString()}"); 
            } finally {
              if (mounted) {
                setState(() {
                  _messages.add(SynqMsg(
                    id: '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(10000)}',
                    text: fileName,
                    type: MsgType.file,
                    senderName: senderN,
                    color: senderC,
                    isMe: false,
                  ));
                  _isTransferring = false;
                  _transferProgress = 0.0;
                });
                _scrollToBottom();
              }
            }
          }
        }
      });
    } catch (e) { rustBootError = e.toString(); }
  }

  void _addSystemMessage(String text) {
    setState(() { _messages.add(SynqMsg(id: '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(10000)}', text: text, type: MsgType.system, senderName: "System", color: _text2, isMe: false, isSystem: true)); });
    _scrollToBottom();
  }

  void _startTimers() {
    _sessionTimer?.cancel();
    _sessionTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_sessionSecondsRemaining > 0) {
        if (_sessionSecondsRemaining == 300) { _showSpatialAlert("5 Minutes remaining in session", const Color(0xFFFFD600), Icons.timer_outlined); }
        if (_sessionSecondsRemaining == 120) { _showSpatialAlert("2 Minutes remaining in session", const Color(0xFFFF9F0A), Icons.timer_outlined); }
        if (mounted) { setState(() => _sessionSecondsRemaining--); }
        
        if (_sessionSecondsRemaining == 0) {
          if (_isHost) {
            _showExtendSessionDialog();
          } else {
            _showMinimalAlert("Waiting for host to extend the session...");
          }
        }
      }
    });

    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (timer) async {
      final payload = await encryptText(plaintext: "CMD|PING|$_myIp|$_myDeviceName");
      List<String> deadPeers = [];
      for (var entry in _peers.entries) {
        if (DateTime.now().difference(entry.value.lastHeartbeat).inSeconds > 40) { deadPeers.add(entry.key); } 
        else { await sendPing(ip: entry.key, port: 4444, payload: payload); }
      }
      if (deadPeers.isNotEmpty) {
        setState(() { 
          for (var ip in deadPeers) { 
            if (!_isHost) {
              _gracefulDisconnect("Host went out of range. Disconnected.");
              return;
            }
            _addSystemMessage("${_peers[ip]!.name} is out of range."); 
            _peers.remove(ip); 
          } 
        });
      }
    });
  }

  Future<void> _openFileViewer(String fileName, String senderName) async {
    // Find the file path from saved location
    String? filePath;
    try {
      if (Platform.isAndroid) {
        // On Android, files are in Downloads/Synq/
        filePath = '/storage/emulated/0/Download/Synq/$fileName';
      } else {
        // On Windows, use the save directory or Downloads
        final downloadsDir = await getDownloadsDirectory();
        String targetDir = _saveDirectory.isEmpty ? (downloadsDir?.path ?? Directory.current.path) : _saveDirectory;
        filePath = '$targetDir${Platform.pathSeparator}$fileName';
      }
    } catch (e) {
      debugPrint("Error finding file: $e");
    }

    if (filePath == null || filePath.isEmpty || !await File(filePath).exists()) {
      _showMinimalAlert("❌ File not found locally");
      return;
    }

    final String resolvedPath = filePath;

    final ext = fileName.toLowerCase().split('.').last;
    final isImage = ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp', 'heic'].contains(ext);
    final isPdf = ext == 'pdf';

    if (isImage) {
      // Show image viewer dialog
      showDialog(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => Center(
          child: Material(
            color: Colors.transparent,
            child: liquidGlassMorphism(
              radius: 24, opacity: 0.05,
              child: Container(
                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.9, maxHeight: MediaQuery.of(context).size.height * 0.8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _panel,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                      ),
                      child: Row(
                        children: [
                          Expanded(child: Text(fileName, style: TextStyle(color: _text1, fontSize: 16, fontWeight: FontWeight.w800), overflow: TextOverflow.ellipsis)),
                          IconButton(icon: Icon(Icons.close_rounded, color: _text1), onPressed: () => Navigator.pop(ctx)),
                        ],
                      ),
                    ),
                    Flexible(
                      child: InteractiveViewer(
                        minScale: 0.5,
                        maxScale: 4.0,
                        child: Image.file(File(resolvedPath), fit: BoxFit.contain),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    } else if (isPdf) {
      // Open PDF with open_filex
      try {
        await OpenFilex.open(resolvedPath);
      } catch (e) {
        _showMinimalAlert("❌ Could not open PDF: $e");
      }
    } else {
      // For other files, try to open with system
      try {
        await OpenFilex.open(resolvedPath);
      } catch (e) {
        _showMinimalAlert("❌ Could not open file: $e");
      }
    }
  }

  void _gracefulDisconnect(String reason) {
    _sessionTimer?.cancel(); _heartbeatTimer?.cancel();
    if (!mounted) { return; }
    
    _closeAllDialogs();
    
    showDialog(
      context: context,
      barrierDismissible: false, 
      builder: (ctx) => PopScope(
        canPop: false,
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: liquidGlassMorphism(
              radius: 32, opacity: 0.1, glowColor: const Color(0xFFFF3366),
              child: Container(
                width: 320, padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.info_outline_rounded, color: Color(0xFFFF3366), size: 56),
                    const SizedBox(height: 24),
                    Text(reason, textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 18, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 32),
                    BouncyCard(
                      onTap: () {
                        _closeAllDialogs();
                        setState(() { _peers.clear(); _messages.clear(); _blockedIps.clear(); _currentScreen = AppScreen.entry; });
                      },
                      child: Container(
                        width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF3366), 
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Text("Return to Home", textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _startAutoDiscovery() async {
    final info = NetworkInfo(); 
    String? resolvedIp = await info.getWifiIP();
    if (resolvedIp == null || resolvedIp == "127.0.0.1") {
      for (var interface in await NetworkInterface.list()) {
        for (var addr in interface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback && (addr.address.startsWith("192.") || addr.address.startsWith("10.") || addr.address.startsWith("172."))) {
             resolvedIp = addr.address; break;
          }
        }
        if (resolvedIp != null && resolvedIp != "127.0.0.1") { break; }
      }
    }
    if (resolvedIp != null && resolvedIp != "127.0.0.1") { _myIp = resolvedIp; }

    Timer.periodic(const Duration(seconds: 10), (timer) async {
      if (_isScanning || _currentScreen == AppScreen.chat || _myIp.isEmpty) { return; }
      _isScanning = true;
      String subnet = _myIp.substring(0, _myIp.lastIndexOf('.') + 1);
      
      for (int i = 1; i <= 254; i += 10) {
        List<Future> batch = [];
        for (int j = i; j < i + 10 && j <= 254; j++) {
          String targetIp = "$subnet$j"; 
          if (targetIp == _myIp) { continue; }
          batch.add(Socket.connect(targetIp, 4444, timeout: const Duration(milliseconds: 300)).then((s) { s.destroy(); }).catchError((e) { debugPrint("Auto scan timeout: $e"); }));
        }
        await Future.wait(batch); 
        await Future.delayed(const Duration(milliseconds: 20)); 
      }
      _isScanning = false;
    });
  }

  void _submitJoinAction() {
    String enteredOtp = _joinPinCtrl.text.trim();
    if (enteredOtp.length == 6) {
      FocusScope.of(context).unfocus();
      _attemptJoinWithOtp(enteredOtp);
    } else {
       _showMinimalAlert("⚠️ Please enter the 6-digit OTP");
    }
  }

  Future<void> _scanQrCodeToJoin() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      _showMinimalAlert("QR scanning is only available on mobile devices");
      return;
    }

    // Request camera permission
    final cameraPermission = await Permission.camera.request();
    if (!cameraPermission.isGranted) {
      _showMinimalAlert("❌ Camera permission required for QR scanning");
      return;
    }

    // Navigate to QR scanner page
    if (!mounted) return;

    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _QrScannerScreen(
          onScan: (String otp) {
            _joinPinCtrl.text = otp;
            Navigator.pop(context);
            _submitJoinAction();
          },
        ),
      ),
    );
  }

  Future<void> _attemptJoinWithOtp(String otp) async {
    setState(() => _isJoining = true);
    _showMinimalAlert("🔍 Scanning network for session...");
    
    final info = NetworkInfo(); 
    String? resolvedIp = await info.getWifiIP();
    if (resolvedIp == null || resolvedIp == "127.0.0.1") {
      for (var interface in await NetworkInterface.list()) {
        for (var addr in interface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback && (addr.address.startsWith("192.") || addr.address.startsWith("10.") || addr.address.startsWith("172."))) {
             resolvedIp = addr.address; break;
          }
        }
        if (resolvedIp != null && resolvedIp != "127.0.0.1") { break; }
      }
    }
    
    if (resolvedIp == null || resolvedIp == "127.0.0.1") {
      _showMinimalAlert("❌ No Wi-Fi connection detected.");
      setState(() => _isJoining = false);
      return;
    }
    
    _myIp = resolvedIp; 
    String subnet = _myIp.substring(0, _myIp.lastIndexOf('.') + 1);
    
    final payload = await encryptText(plaintext: "SYNQ_OTP|$_myIp|$otp|$_myDeviceName");
    
    for (int i = 1; i <= 254; i += 20) {
      if (_currentScreen != AppScreen.joinSetup) { return; }
      List<Future> batch = [];
      for (int j = i; j < i + 20 && j <= 254; j++) {
        String targetIp = "$subnet$j"; 
        if (targetIp == _myIp) { continue; }
        batch.add(
          Socket.connect(targetIp, 4444, timeout: const Duration(milliseconds: 150)).then((socket) {
            socket.destroy();
            sendPing(ip: targetIp, port: 4444, payload: payload);
          }).catchError((e) { debugPrint("Join scan timeout: $e"); })
        );
      }
      await Future.wait(batch);
      await Future.delayed(const Duration(milliseconds: 10));
    }
    
    int waitLoops = 0;
    while (_currentScreen == AppScreen.joinSetup && waitLoops < 20) {
       await Future.delayed(const Duration(milliseconds: 200));
       waitLoops++;
    }
    
    if (mounted && _currentScreen == AppScreen.joinSetup) {
       _showMinimalAlert("❌ No session found with that OTP.");
       setState(() => _isJoining = false);
    }
  }

  int _getFilterIndex() {
    if (_currentFilter == MsgType.text) { return 1; }
    if (_currentFilter == MsgType.file) { return 2; }
    if (_currentFilter == MsgType.code) { return 3; }
    return 0;
  }

  Widget _buildChatBubble(SynqMsg msg) {
    if (msg.isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: liquidGlassMorphism(
            radius: 100, opacity: 0.05,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text(msg.text, style: TextStyle(color: _text2, fontSize: 12, fontWeight: FontWeight.w800))
            )
          )
        ),
      );
    }

    Widget contentWidget;
    if (msg.type == MsgType.code) {
      contentWidget = Text(msg.text, style: TextStyle(fontFamily: 'Courier', color: _isDarkMode ? const Color(0xFF00FFC2) : const Color(0xFF00C090), height: 1.5, fontSize: 14));
    } else if (msg.type == MsgType.file) {
      contentWidget = GestureDetector(
        onTap: () => _openFileViewer(msg.text, msg.senderName),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.file_present_rounded, color: _text1, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text(msg.text, style: TextStyle(color: _text1, fontWeight: FontWeight.w800, fontSize: 15), softWrap: true)),
          const SizedBox(width: 8),
          Icon(Icons.open_in_new_rounded, color: _text2, size: 16),
        ]),
      );
    } else {
      contentWidget = Text(msg.text, style: TextStyle(color: _text1, fontSize: 16, height: 1.4, fontWeight: FontWeight.w500));
    }

    Color baseColor = msg.isMe ? _myColor : msg.color;
    Color bubbleBgColor = msg.type == MsgType.code
      ? (_isDarkMode ? const Color(0xFF0A0A0E).withValues(alpha: 0.6) : Colors.black.withValues(alpha: 0.05))
      : baseColor.withValues(alpha: _isDarkMode ? 0.15 : 0.2);
    BoxBorder? bubbleBorder = Border.all(color: baseColor.withValues(alpha: 0.3), width: 1.0);

    return Align(
      alignment: msg.isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPressStart: (details) {
          if (msg.type == MsgType.text || msg.type == MsgType.code) {
            _showContextMenu(details.globalPosition, msg);
          }
        },
        onSecondaryTapDown: (details) {
          if (msg.type == MsgType.text || msg.type == MsgType.code) {
            _showContextMenu(details.globalPosition, msg);
          }
        },
        child: Column(
          crossAxisAlignment: msg.isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text("${msg.senderName} • ${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}", style: TextStyle(fontSize: 11, color: _text2, fontWeight: FontWeight.w800)),
                  if (msg.isPrivate) ...[
                    const SizedBox(width: 8),
                    Icon(Icons.lock_rounded, size: 12, color: _myColor),
                    const SizedBox(width: 2),
                    Text("Private", style: TextStyle(fontSize: 10, color: _myColor, fontWeight: FontWeight.w900)),
                  ],
                ],
              ),
            ),
            Container(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
              margin: EdgeInsets.only(left: msg.isMe ? 80 : 20, right: msg.isMe ? 20 : 80, bottom: 16),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                color: bubbleBgColor,
                border: bubbleBorder,
                borderRadius: BorderRadius.only(topLeft: const Radius.circular(24), topRight: const Radius.circular(24), bottomLeft: msg.isMe ? const Radius.circular(24) : const Radius.circular(8), bottomRight: msg.isMe ? const Radius.circular(8) : const Radius.circular(24)),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 8, offset: const Offset(0, 4))
                ]
              ),
              child: contentWidget,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleSendText() async {
    if (_peers.isEmpty || _msgCtrl.text.trim().isEmpty) { return; }
    String textToSend = _msgCtrl.text.trim();

    // Determine recipients: selected ones or all peers if none selected
    final recipients = _selectedRecipients.isEmpty ? _peers.keys.toSet() : _selectedRecipients;
    final isPrivate = _selectedRecipients.isNotEmpty;
    final msgId = '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(10000)}';

    setState(() {
      _messages.add(SynqMsg(
        id: msgId,
        text: textToSend,
        type: _selectedInputType,
        senderName: _myDeviceName,
        color: _myColor,
        isMe: true,
        isPrivate: isPrivate,
      ));
      _isScrolledUp = false;
      _selectedRecipients.clear(); // Clear selection after sending
    });
    _msgCtrl.clear();
    _scrollToBottom();

    try {
      String prefix = _selectedInputType == MsgType.code ? "CODE" : "TEXT";
      // Format: MSG|TYPE|SENDER_IP|RECIPIENT_IPS|MSG_ID|CONTENT
      final recipientList = recipients.isEmpty ? "ALL" : recipients.join(",");
      final payload = await encryptText(plaintext: "MSG|$prefix|$_myIp|$recipientList|$msgId|$textToSend");
      for (String ip in recipients) {
        await sendPing(ip: ip, port: 4444, payload: payload);
      }
    } catch (e) { _showMinimalAlert("❌ Network Error."); }
  }

  void _showRecipientSelector() {
    if (_peers.isEmpty) {
      _showMinimalAlert("⚠️ No connected peers");
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => liquidGlassMorphism(
        radius: 24, opacity: 0.15,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text("Select Recipients", style: TextStyle(color: _text1, fontSize: 20, fontWeight: FontWeight.w900)),
                  if (_selectedRecipients.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(() => _selectedRecipients.clear()),
                      child: Text("Clear All", style: TextStyle(color: _text2, fontWeight: FontWeight.w800)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(_selectedRecipients.isEmpty
                  ? "Tap to select. Empty = send to all."
                  : "${_selectedRecipients.length} recipient(s) selected",
                style: TextStyle(color: _text2, fontSize: 13)),
              const SizedBox(height: 16),
              ..._peers.entries.map((entry) {
                final ip = entry.key;
                final peer = entry.value;
                final isSelected = _selectedRecipients.contains(ip);
                return BouncyCard(
                  onTap: () => setState(() {
                    if (isSelected) {
                      _selectedRecipients.remove(ip);
                    } else {
                      _selectedRecipients.add(ip);
                    }
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: isSelected ? peer.color.withValues(alpha: 0.2) : (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: isSelected ? peer.color : (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.1), width: isSelected ? 2 : 1),
                    ),
                    child: Row(
                      children: [
                        _buildAvatar(name: peer.name, color: peer.color, isHost: false, size: 32),
                        const SizedBox(width: 12),
                        Expanded(child: Text(peer.name, style: TextStyle(color: _text1, fontSize: 16, fontWeight: FontWeight.w600))),
                        if (isSelected)
                          Icon(Icons.check_circle_rounded, color: peer.color, size: 24)
                        else
                          Icon(Icons.radio_button_unchecked_rounded, color: _text2, size: 24),
                      ],
                    ),
                  ),
                );
              }).toList(),
              const SizedBox(height: 16),
              BouncyCard(
                onTap: () => Navigator.pop(ctx),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(color: _myColor, borderRadius: BorderRadius.circular(16)),
                  child: const Text("Done", textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w900)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _processFolderInDart(String folderPath, String folderName) async {
    try { await resetCancel(); } catch (e) { debugPrint(e.toString()); }
    if (mounted) { setState(() { _isTransferring = true; _transferProgress = 0.0; _transferState = "📤 Preparing Folder..."; }); }
    
    Directory dir = Directory(folderPath);
    List<File> filesToSend = [];
    
    await for (var entity in dir.list(recursive: true, followLinks: false).handleError((e) { debugPrint(e.toString()); })) {
      if (entity is File) { filesToSend.add(entity); }
    }

    if (filesToSend.isEmpty) {
      _showMinimalAlert("⚠️ Folder is empty.");
      if (mounted) { setState(() { _isTransferring = false; }); }
      return;
    }

    int fileCount = 0;
    for (var file in filesToSend) {
      if (_isCancelled) { break; }
      fileCount++;
      String relativePath = file.path.substring(folderPath.length).replaceAll(Platform.pathSeparator, '/');
      if (relativePath.startsWith('/')) { relativePath = relativePath.substring(1); }
      String sendName = "$folderName/$relativePath";
      
      try {
        for (String ip in _peers.keys) {
          final sendResult = await sendFile(ip: ip, port: 4444, filePath: file.path, fileName: sendName);
          if (sendResult == "Cancelled") { break; }
        }
      } catch (e) { _showMinimalAlert("❌ Error sending $sendName"); }
    }
    
    if (_isCancelled) {
      _showMinimalAlert("🚫 Transfer cancelled.");
    } else if (fileCount > 0) {
      _showMinimalAlert("✅ Sent Folder: $folderName ($fileCount files)");
    }
    if (mounted) {
      setState(() { 
        _isTransferring = false; _transferProgress = 0.0; 
        _isScrolledUp = false;
      });
    }
    _scrollToBottom();
  }

  Future<void> _handleSendFile() async {
    if (_peers.isEmpty) { _showMinimalAlert("⚠️ Connect to a device first."); return; }
    if (_isPickingFile) { return; }
    _isPickingFile = true; 
    try { 
      dynamic result;
      // ignore: deprecated_member_use
      try { result = await FilePicker.pickFiles(allowMultiple: true); } catch (e) { debugPrint(e.toString()); }
      List<dynamic> files = [];

      if (result is List) { files = result; } else if (result != null) { try { files = result.files ?? []; } catch(e) { debugPrint(e.toString()); } }

      if (files.isNotEmpty) {
        try { await resetCancel(); } catch (e) { debugPrint(e.toString()); }

        for (dynamic file in files) {
          if (_isCancelled) { break; }
          String? path; String name = "Unknown";
          
          try { path = file.path; } catch(e) { debugPrint(e.toString()); }
          try { name = file.name ?? "Unknown"; } catch(e) { if (path != null) { name = path.split(Platform.pathSeparator).last; } }

          if (path == null) { continue; }

          try {
            for (String ip in _peers.keys) {
              try { await sendFile(ip: ip, port: 4444, filePath: path, fileName: name); } catch(e){ debugPrint("File send error: $e"); }
            }
            if (!_isCancelled) {
               setState(() {
                 _messages.add(SynqMsg(
                   id: '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(10000)}',
                   text: name,
                   type: MsgType.file,
                   senderName: _myDeviceName,
                   color: _myColor,
                   isMe: true,
                 ));
                 _isScrolledUp = false;
               });
               _scrollToBottom();
            }
          } catch (e) { _showMinimalAlert("❌ Error: $e"); }
        }
        if (mounted) { setState(() { _isTransferring = false; _transferProgress = 0.0; }); }
      }
    } catch (e) {
      _showMinimalAlert("❌ Picker Error: $e");
    } finally { _isPickingFile = false; }
  }

  Widget _buildOtpBoxes() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(6, (index) {
        bool hasText = _joinPinCtrl.text.length > index;
        bool isActive = _joinPinCtrl.text.length == index;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 6),
          width: 45, height: 55,
          decoration: BoxDecoration(
            color: isActive ? userColors[1].withValues(alpha: 0.2) : _panel.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: hasText ? userColors[1] : (isActive ? userColors[1].withValues(alpha: 0.5) : (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.1)), width: 1.5),
          ),
          alignment: Alignment.center,
          child: Text(hasText ? _joinPinCtrl.text[index] : "", style: TextStyle(color: userColors[1], fontSize: 24, fontWeight: FontWeight.w900)),
        );
      }),
    );
  }

  Widget _buildEntryScreen() {
    return LayoutBuilder(
      key: const ValueKey('entry_screen'),
      builder: (context, constraints) {
        bool isMobile = constraints.maxWidth < 600;
        return SafeArea(
          child: Stack(
            children: [
              Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(32.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text("SYNQ", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 52, fontWeight: FontWeight.w900, letterSpacing: 6)),
                      const SizedBox(height: 12),
                      Text("Set your identity to begin.", textAlign: TextAlign.center, style: TextStyle(color: _text2, fontSize: 16)),
                      const SizedBox(height: 80),
                      Center(
                        child: Container(
                          width: isMobile ? double.infinity : 400,
                          decoration: BoxDecoration(
                            border: Border(bottom: BorderSide(color: _text1.withValues(alpha: 0.2), width: 2))
                          ),
                          child: TextField(
                            controller: _nameCtrl, textAlign: TextAlign.center,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => FocusScope.of(context).unfocus(),
                            style: TextStyle(
                              color: _text1, fontSize: 36, fontWeight: FontWeight.w900, 
                              shadows: [Shadow(color: _text1.withValues(alpha: 0.2), blurRadius: 20)]
                            ),
                            decoration: InputDecoration(border: InputBorder.none, hintText: "Your Name", hintStyle: TextStyle(color: _text2.withValues(alpha: 0.3))),
                            onChanged: (v) async { _myDeviceName = v; final p = await SharedPreferences.getInstance(); p.setString('custom_device_name', v); },
                          ),
                        ),
                      ),
                      const SizedBox(height: 80),
                      Flex(
                        direction: isMobile ? Axis.vertical : Axis.horizontal,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ParallaxActionCard(
                            title: "Host Session", icon: Icons.wifi_tethering_rounded, color: userColors[0], isMobile: isMobile, panelColor: _panel, textColor: _text1,
                            onTap: () => setState(() { _isHost = true; _myColor = userColors[0]; _currentScreen = AppScreen.hostSetup; })
                          ),
                          SizedBox(width: isMobile ? 0 : 24, height: isMobile ? 24 : 0),
                          ParallaxActionCard(
                            title: "Join Session", icon: Icons.login_rounded, color: userColors[1], isMobile: isMobile, panelColor: _panel, textColor: _text1,
                            onTap: () => setState(() { _isHost = false; _isJoining = false; _joinPinCtrl.clear(); _currentScreen = AppScreen.joinSetup; })
                          ),
                        ],
                      )
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      }
    );
  }

  Widget _buildHostSetup() {
    return SafeArea(
      key: const ValueKey('host_setup'),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.topLeft,
                child: BouncyCard(
                  onTap: () => setState(() => _currentScreen = AppScreen.entry),
                  child: Padding(padding: const EdgeInsets.all(24), child: Icon(Icons.arrow_back_ios_new_rounded, color: _text1, size: 28)),
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text("Name Your Session", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: -1)),
                          const SizedBox(height: 12),
                          Text("Give this room a recognizable name.", textAlign: TextAlign.center, style: TextStyle(color: _text2, fontSize: 16)),
                          const SizedBox(height: 56),
                          liquidGlassMorphism(
                            radius: 24, opacity: 0.1, glowColor: userColors[0],
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                              child: TextField(
                                controller: _sessionNameCtrl, style: TextStyle(color: _text1, fontSize: 24, fontWeight: FontWeight.w800), textAlign: TextAlign.center,
                                textInputAction: TextInputAction.go,
                                onEditingComplete: _submitHostAction,
                                onSubmitted: (_) => _submitHostAction(),
                                decoration: InputDecoration(hintText: "E.g. Project Sync", hintStyle: TextStyle(color: _text2.withValues(alpha: 0.5)), border: InputBorder.none),
                              ),
                            ),
                          ),
                          const SizedBox(height: 56),
                          BouncyCard(
                            onTap: _submitHostAction,
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 24),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [userColors[0], userColors[0].withValues(alpha: 0.7)]), 
                                borderRadius: BorderRadius.circular(24), 
                                boxShadow: [BoxShadow(color: userColors[0].withValues(alpha: 0.4), blurRadius: 20, offset: const Offset(0, 8))]
                              ),
                              child: const Text("Generate OTP & Start", textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontSize: 18, fontWeight: FontWeight.w900)),
                            ),
                          )
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildJoinSetup() {
    return SafeArea(
      key: const ValueKey('join_setup'),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.topLeft,
                child: BouncyCard(
                  onTap: () => setState(() => _currentScreen = AppScreen.entry),
                  child: Padding(padding: const EdgeInsets.all(24), child: Icon(Icons.arrow_back_ios_new_rounded, color: _text1, size: 28)),
                ),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text("Join Session", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: -1)),
                          const SizedBox(height: 12),
                          Text("Enter the 6-digit OTP provided by the Host.", textAlign: TextAlign.center, style: TextStyle(color: _text2, fontSize: 16)),
                          const SizedBox(height: 56),
                          GestureDetector(
                            onTap: () => FocusScope.of(context).requestFocus(_otpFocusNode),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Opacity(
                                  opacity: 0,
                                  child: TextField(
                                    controller: _joinPinCtrl, keyboardType: TextInputType.number, maxLength: 6,
                                    focusNode: _otpFocusNode,
                                    autofocus: true,
                                    onChanged: (v) { setState((){}); if(v.length == 6) _submitJoinAction(); },
                                    decoration: const InputDecoration(counterText: ""),
                                  )
                                ),
                                _buildOtpBoxes(),
                              ]
                            )
                          ),
                          const SizedBox(height: 56),
                          RadarButton(
                            isScanning: _isJoining,
                            onTap: _submitJoinAction,
                            color: userColors[1],
                            text: "Find & Join",
                            textColor: Colors.black,
                          ),
                          const SizedBox(height: 24),
                          // QR Code scan button for mobile
                          if (Platform.isAndroid || Platform.isIOS)
                            RadarButton(
                              isScanning: false,
                              onTap: _scanQrCodeToJoin,
                              color: userColors[0],
                              text: "Scan QR Code",
                              textColor: Colors.black,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChatScreen() {
    List<SynqMsg> filtered = _currentFilter == null ? _messages : _messages.where((m) => m.type == _currentFilter).toList();

    return DropTarget(
      key: const ValueKey('chat_screen'),
      onDragEntered: (_) => setState(() => _isDragging = true),
      onDragExited: (_) => setState(() => _isDragging = false),
      onDragDone: (details) async {
        setState(() => _isDragging = false);
        if (_peers.isEmpty) { return; }
        for (var file in details.files) {
          try {
            if (Directory(file.path).existsSync()) {
              await _processFolderInDart(file.path, file.name);
            } else if (File(file.path).existsSync()) {
              for (String ip in _peers.keys) {
                try { await sendFile(ip: ip, port: 4444, filePath: file.path, fileName: file.name); } catch (e) {}
              }
              setState(() {
                _messages.add(SynqMsg(
                  id: '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(10000)}',
                  text: file.name,
                  type: MsgType.file,
                  senderName: _myDeviceName,
                  color: _myColor,
                  isMe: true,
                ));
              });
            }
          } catch (e) { debugPrint("Drag drop error: $e"); }
        }
      },
      child: Container(
        color: _bg,
        child: Stack(
          children: [
            Positioned.fill(child: AnimMasterStarfield(glowColor: _myColor, isDark: _isDarkMode)),

            NotificationListener<UserScrollNotification>(
              onNotification: (notification) {
                if (_scrollCtrl.hasClients) {
                  if (_scrollCtrl.offset > 100 && !_isScrolledUp) {
                    setState(() => _isScrolledUp = true);
                  } else if (_scrollCtrl.offset <= 100 && _isScrolledUp) {
                    setState(() => _isScrolledUp = false);
                  }
                }
                return true;
              },
              child: ListView.builder(
                controller: _scrollCtrl,
                reverse: true,
                padding: const EdgeInsets.only(top: 180, bottom: 180),
                itemCount: filtered.length,
                itemBuilder: (c, i) => _buildChatBubble(filtered[filtered.length - 1 - i]),
              ),
            ),

            if (_isTransferring)
              Positioned(
                top: 140,
                left: 20,
                right: 20,
                child: liquidGlassMorphism(
                  radius: 16,
                  opacity: 0.15,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "$_transferState: $_transferFileName - ${(_transferProgress * 100).toStringAsFixed(1)}%",
                          style: TextStyle(color: _myColor, fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        Directionality(
                          textDirection: _transferState.contains("Sending") ? TextDirection.ltr : TextDirection.rtl,
                          child: LinearProgressIndicator(
                            value: _transferProgress > 0 ? _transferProgress : null,
                            backgroundColor: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.1),
                            color: _myColor,
                            minHeight: 4,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            AnimatedAlign(
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topLeft,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(top: 16, left: 16),
                  child: liquidGlassMorphism(
                    radius: 20,
                    opacity: 0.15,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_sessionName, style: TextStyle(color: _text1, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOutCubic,
                            child: _isScrolledUp
                                ? const SizedBox.shrink()
                                : Padding(padding: const EdgeInsets.only(left: 8), child: Text(_hostName, style: TextStyle(color: _text2, fontSize: 12, fontWeight: FontWeight.w600))),
                          ),
                          if (_isHost && _sessionOtp.isNotEmpty) ...[
                            const SizedBox(width: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: userColors[0].withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: userColors[0].withValues(alpha: 0.5)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.vpn_key_rounded, size: 14, color: userColors[0]),
                                  const SizedBox(width: 4),
                                  Text(_sessionOtp, style: TextStyle(color: userColors[0], fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: 2)),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            AnimatedAlign(
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOutCubic,
              alignment: _isScrolledUp ? Alignment.topRight : Alignment.topLeft,
              child: SafeArea(
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 300),
                  opacity: _isScrolledUp ? 0.0 : 1.0,
                  child: IgnorePointer(
                    ignoring: _isScrolledUp,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 72, left: 16, right: 16),
                      child: _buildParticipantList(compact: false),
                    ),
                  ),
                ),
              ),
            ),

            AnimatedAlign(
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOutCubic,
              alignment: _isScrolledUp ? Alignment.topCenter : Alignment.topLeft,
              child: SafeArea(
                child: AnimatedPadding(
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOutCubic,
                  padding: EdgeInsets.only(top: _isScrolledUp ? 84 : 124, left: _isScrolledUp ? 0 : 16),
                  child: MagnifyingScrubBar(
                    isDark: _isDarkMode,
                    labels: const ["ALL", "TEXT", "FILE", "CODE"],
                    selectedIndex: _getFilterIndex(),
                    itemWidth: 56,
                    height: 38,
                    accentColor: _myColor,
                    onSelect: (idx) {
                      setState(() {
                        if (idx == 0) {
                          _currentFilter = null;
                        } else if (idx == 1) {
                          _currentFilter = MsgType.text;
                        } else if (idx == 2) {
                          _currentFilter = MsgType.file;
                        } else if (idx == 3) {
                          _currentFilter = MsgType.code;
                        }
                      });
                    },
                  ),
                ),
              ),
            ),

            AnimatedAlign(
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topRight,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(top: 16, right: 16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          "${_sessionSecondsRemaining ~/ 60}:${(_sessionSecondsRemaining % 60).toString().padLeft(2, '0')}",
                          style: const TextStyle(color: Color(0xFFFF3366), fontWeight: FontWeight.w900, fontSize: 14),
                        ),
                      ),
                      const SizedBox(width: 12),
                      MagnifyingScrubBar(
                        isDark: _isDarkMode,
                        icons: [Icons.people_alt_rounded, _isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded, Icons.key_rounded, Icons.content_copy_rounded, Icons.power_settings_new_rounded],
                        specificColors: [userColors[1], userColors[2], userColors[0], userColors[3], Colors.redAccent],
                        selectedIndex: -1,
                        itemWidth: 46,
                        height: 38,
                        accentColor: Colors.white,
                        onSelect: (idx) async {
                          if (idx == 0) {
                            _showUsersBubble();
                          } else if (idx == 1) {
                            setState(() => _isDarkMode = !_isDarkMode);
                            final p = await SharedPreferences.getInstance();
                            p.setBool('is_dark_mode', _isDarkMode);
                          } else if (idx == 2) {
                            _showOtpBubble();
                          } else if (idx == 3) {
                            setState(() => _autoSaveClipboard = !_autoSaveClipboard);
                            final p = await SharedPreferences.getInstance();
                            p.setBool('auto_save_clipboard', _autoSaveClipboard);
                            _showMinimalAlert(_autoSaveClipboard ? "📋 Clipboard auto-save enabled" : "📋 Clipboard auto-save disabled");
                          } else if (idx == 4) {
                            _showExitConfirmation();
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),

            AnimatedAlign(
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 24, left: 16, right: 16),
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    child: _isScrolledUp
                        ? BouncyCard(
                            onTap: () {
                              setState(() => _isScrolledUp = false);
                              _scrollToBottom();
                            },
                            child: liquidGlassMorphism(
                              radius: 30,
                              opacity: 0.2,
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Icon(Icons.keyboard_arrow_down_rounded, color: _myColor, size: 28),
                              ),
                            ),
                          )
                        : _buildChatInputArea(),
                  ),
                ),
              ),
            ),

            if (_isDragging)
              Positioned.fill(
                child: liquidGlassMorphism(
                  radius: 0,
                  opacity: 0.15,
                  glowColor: _myColor,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.cloud_upload_rounded, size: 100, color: _myColor),
                        const SizedBox(height: 24),
                        Text("Drop to send to ${_peers.length} peers", style: TextStyle(color: _myColor, fontSize: 24, fontWeight: FontWeight.w900)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildChatInputArea() {
    return liquidGlassMorphism(
      radius: 32,
      opacity: 0.15,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selectedRecipients.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Icon(Icons.lock_rounded, size: 14, color: _myColor),
                    ..._selectedRecipients.map((ip) {
                      final peer = _peers[ip];
                      if (peer == null) return const SizedBox.shrink();
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: peer.color.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: peer.color.withValues(alpha: 0.5)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(peer.name, style: TextStyle(color: peer.color, fontSize: 12, fontWeight: FontWeight.w800)),
                            const SizedBox(width: 4),
                            GestureDetector(
                              onTap: () => setState(() => _selectedRecipients.remove(ip)),
                              child: Icon(Icons.close_rounded, size: 14, color: peer.color),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: MagnifyingScrubBar(
                    isDark: _isDarkMode,
                    icons: const [Icons.code_rounded, Icons.attach_file_rounded, Icons.people_alt_rounded],
                    selectedIndex: _selectedInputType == MsgType.code ? 0 : -1,
                    itemWidth: 50,
                    height: 48,
                    accentColor: _myColor,
                    onSelect: (idx) {
                      if (idx == 0) {
                        setState(() => _selectedInputType = _selectedInputType == MsgType.code ? MsgType.text : MsgType.code);
                      } else if (idx == 1) {
                        _handleSendFile();
                      } else if (idx == 2) {
                        _showRecipientSelector();
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Focus(
                    focusNode: _msgFocusNode,
                    child: TextField(
                      controller: _msgCtrl,
                      cursorColor: _myColor,
                      style: TextStyle(color: _text1, fontSize: 16),
                      keyboardType: _selectedInputType == MsgType.code ? TextInputType.visiblePassword : TextInputType.multiline,
                      autocorrect: _selectedInputType != MsgType.code,
                      enableSuggestions: _selectedInputType != MsgType.code,
                      textInputAction: TextInputAction.newline,
                      inputFormatters: [LengthLimitingTextInputFormatter(50000)],
                      minLines: 1,
                      maxLines: 5,
                      decoration: InputDecoration(
                        counterText: "",
                        hintText: _selectedInputType == MsgType.code ? "Paste code..." : "Message...",
                        hintStyle: TextStyle(color: _text2.withValues(alpha: 0.5)),
                        filled: true,
                        fillColor: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.05),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(32), borderSide: BorderSide.none),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_msgCtrl.text.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: BouncyCard(
                                  onTap: () => _msgCtrl.clear(),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(color: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.1), shape: BoxShape.circle),
                                    child: Icon(Icons.close_rounded, color: _text2, size: 16),
                                  ),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.only(right: 6.0),
                              child: BouncyCard(
                                onTap: _handleSendText,
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(color: _myColor.withValues(alpha: 0.2), shape: BoxShape.circle),
                                  child: Icon(Icons.send_rounded, color: _myColor, size: 18),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Stack(
          children: [
            if (_currentScreen != AppScreen.chat)
              Positioned.fill(
                child: AnimMasterStarfield(
                  glowColor: userColors[0], 
                  isDark: _isDarkMode,
                ),
              ),

            AnimatedSwitcher(
              duration: const Duration(milliseconds: 800),
              transitionBuilder: (Widget child, Animation<double> animation) {
                return FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.9, end: 1.0).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
                    child: child,
                  ),
                );
              },
              child: _currentScreen == AppScreen.entry ? _buildEntryScreen() :
                     _currentScreen == AppScreen.hostSetup ? _buildHostSetup() :
                     _currentScreen == AppScreen.joinSetup ? _buildJoinSetup() :
                     _buildChatScreen(),
            ),

            if (_currentScreen != AppScreen.chat)
              Positioned(
                top: 16, right: 16,
                child: SafeArea(
                  child: BouncyCard(
                    onTap: () async {
                      setState(() => _isDarkMode = !_isDarkMode);
                      final p = await SharedPreferences.getInstance(); 
                      p.setBool('is_dark_mode', _isDarkMode);
                    },
                    child: liquidGlassMorphism(
                      radius: 30, opacity: 0.15,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded, color: _text1, size: 16),
                            const SizedBox(width: 8),
                            Text(_isDarkMode ? "Dark Theme" : "Light Theme", style: TextStyle(color: _text1, fontWeight: FontWeight.w800, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// QR Scanner Screen for mobile join
class _QrScannerScreen extends StatefulWidget {
  final Function(String) onScan;
  const _QrScannerScreen({required this.onScan});

  @override
  State<_QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<_QrScannerScreen> {
  MobileScannerController controller = MobileScannerController();
  bool _scanned = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text("Scan QR Code", style: TextStyle(color: Colors.white)),
        iconTheme: IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: Icon(Icons.flash_on, color: Colors.white),
            onPressed: () => controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: controller,
            onDetect: (capture) {
              if (_scanned) return;
              final List<Barcode> barcodes = capture.barcodes;
              for (final barcode in barcodes) {
                if (barcode.rawValue != null && barcode.rawValue!.startsWith('synq://join')) {
                  setState(() => _scanned = true);
                  final uri = Uri.parse(barcode.rawValue!);
                  final otp = uri.queryParameters['otp'];
                  if (otp != null && otp.length == 6) {
                    widget.onScan(otp);
                    return;
                  }
                }
              }
            },
          ),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          Positioned(
            bottom: 80,
            left: 0,
            right: 0,
            child: Text(
              "Align QR code within frame",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

