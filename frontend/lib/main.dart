import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

const String kStopBackgroundActionId = 'stop_background';
const int kForegroundNotificationId = 888;
const String kForegroundChannelId = 'synq_foreground';

Future<void> showBackgroundNotification(FlutterLocalNotificationsPlugin plugin) async {
  const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
    kForegroundChannelId,
    'Synq Background Service',
    importance: Importance.low,
    priority: Priority.low,
    ongoing: true,
    autoCancel: false,
    showWhen: false,
    actions: <AndroidNotificationAction>[
      AndroidNotificationAction(
        kStopBackgroundActionId,
        'Stop Background',
        showsUserInterface: false,
        cancelNotification: true,
      ),
    ],
  );
  await plugin.show(
    id: kForegroundNotificationId,
    title: 'Synq is Active',
    body: 'Running securely in the background',
    notificationDetails: const NotificationDetails(android: androidDetails),
  );
}

@pragma('vm:entry-point')
void onNotificationAction(NotificationResponse response) {
  if (response.actionId == kStopBackgroundActionId) {
    FlutterBackgroundService().invoke('stopService');
    FlutterLocalNotificationsPlugin().cancel(id: kForegroundNotificationId);
  }
}

@pragma('vm:entry-point')
void onBackgroundStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  WidgetsFlutterBinding.ensureInitialized();
  final FlutterLocalNotificationsPlugin notifications = FlutterLocalNotificationsPlugin();
  const AndroidInitializationSettings androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  await notifications.initialize(
    settings: const InitializationSettings(android: androidInit),
    onDidReceiveNotificationResponse: onNotificationAction,
    onDidReceiveBackgroundNotificationResponse: onNotificationAction,
  );
  if (service is AndroidServiceInstance) {
    service.on('setAsForeground').listen((event) => service.setAsForegroundService());
    service.on('setAsBackground').listen((event) => service.setAsBackgroundService());
    await showBackgroundNotification(notifications);
  }
  Timer? heartbeatTimer;
  service.on('stopService').listen((event) async {
    heartbeatTimer?.cancel();
    heartbeatTimer = null;
    await notifications.cancel(id: kForegroundNotificationId);
    service.stopSelf();
  });
  heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (timer) async {
    if (service is AndroidServiceInstance) {
      await showBackgroundNotification(notifications);
    }
  });
}

Future<void> initializeBackgroundService() async {
  final service = FlutterBackgroundService();
  const AndroidNotificationChannel channel = AndroidNotificationChannel(kForegroundChannelId, 'Synq Background Service', importance: Importance.low);
  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
  if (Platform.isAndroid) {
    const AndroidInitializationSettings androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await flutterLocalNotificationsPlugin.initialize(
      settings: const InitializationSettings(android: androidInit),
      onDidReceiveNotificationResponse: onNotificationAction,
      onDidReceiveBackgroundNotificationResponse: onNotificationAction,
    );
    await flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.createNotificationChannel(channel);
  }
  await service.configure(
    androidConfiguration: AndroidConfiguration(onStart: onBackgroundStart, autoStart: true, isForegroundMode: true, notificationChannelId: kForegroundChannelId, initialNotificationTitle: 'Synq', initialNotificationContent: 'Active', foregroundServiceNotificationId: kForegroundNotificationId),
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
      Size adaptiveWindowSize = const Size(860, 700);
      Size adaptiveMinSize = const Size(360, 520);
      try {
        final displays = WidgetsBinding.instance.platformDispatcher.displays;
        if (displays.isNotEmpty) {
          final primary = displays.first;
          final dpr = primary.devicePixelRatio > 0 ? primary.devicePixelRatio : 1.0;
          final logicalWidth = primary.size.width / dpr;
          final logicalHeight = primary.size.height / dpr;
          final maxUsableW = max(360.0, logicalWidth - 40.0);
          final maxUsableH = max(520.0, logicalHeight - 80.0);
          final targetW = (logicalWidth * 0.54).clamp(420.0, min(1020.0, maxUsableW)).toDouble();
          final targetH = (logicalHeight * 0.84).clamp(560.0, min(1033.0, maxUsableH)).toDouble();
          adaptiveWindowSize = Size(targetW, targetH);
          adaptiveMinSize = Size(min(360.0, maxUsableW), min(520.0, maxUsableH));
        }
      } catch (e) {
        debugPrint("Display size detection error: $e");
      }

      WindowOptions windowOptions = WindowOptions(
        size: adaptiveWindowSize,
        minimumSize: adaptiveMinSize,
        center: true,
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
        titleBarStyle: TitleBarStyle.normal,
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

class _StaticWallpaper extends StatelessWidget {
  final bool isDark;
  final bool isChat;
  const _StaticWallpaper({required this.isDark, required this.isChat});

  @override
  Widget build(BuildContext context) {
    final String assetPath = isChat
        ? (isDark ? 'assets/wallpapers/chat_dark.jpg' : 'assets/wallpapers/chat_light.jpg')
        : (isDark ? 'assets/wallpapers/home_dark.jpg' : 'assets/wallpapers/home_light.jpg');
    final Color baseColor = isDark ? const Color(0xFF080D18) : const Color(0xFFEEF2F8);
    final Color overlayColor = isDark
        ? const Color(0xFF080D18).withValues(alpha: isChat ? 0.30 : 0.16)
        : const Color(0xFFEEF2F8).withValues(alpha: isChat ? 0.18 : 0.08);

    return ColoredBox(
      color: baseColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            assetPath,
            fit: BoxFit.cover,
            alignment: Alignment.center,
            width: double.infinity,
            height: double.infinity,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
          ),
          ColoredBox(color: overlayColor),
        ],
      ),
    );
  }
}

/// Hot-dog / Oreo menu icon: thin outer bars + fuller rounded center bar
class _OreoHotDogMenuIcon extends StatelessWidget {
  final Color color;
  final double size;
  const _OreoHotDogMenuIcon({required this.color, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _OreoHotDogPainter(color: color),
    );
  }
}

class _OreoHotDogPainter extends CustomPainter {
  final Color color;
  const _OreoHotDogPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color..style = PaintingStyle.fill;
    final w = size.width;
    final h = size.height;

    // Top cookie / bun
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(w / 2, h * 0.24), width: w * 0.62, height: h * 0.13),
        Radius.circular(h * 0.07),
      ),
      paint,
    );
    // Center cream / hot-dog (wider & slightly fuller)
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(w / 2, h * 0.50), width: w * 0.90, height: h * 0.18),
        Radius.circular(h * 0.09),
      ),
      paint,
    );
    // Bottom cookie / bun
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(w / 2, h * 0.76), width: w * 0.62, height: h * 0.13),
        Radius.circular(h * 0.07),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _OreoHotDogPainter oldDelegate) => oldDelegate.color != color;
}

enum AppScreen { entry, hostSetup, joinSetup, chat }
enum MsgType { text, code, file, system }

class Peer {
  final String ip;
  String name;
  final Color color;
  String platform;
  bool isHost;
  DateTime lastHeartbeat;
  Peer({
    required this.ip,
    required this.name,
    required this.color,
    required this.lastHeartbeat,
    this.platform = 'unknown',
    this.isHost = false,
  });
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
  final String? subtitle;
  final IconData icon;
  final Color color;
  final bool isMobile;
  final Color panelColor;
  final Color textColor;
  final bool isDark;
  final VoidCallback onTap;

  const ParallaxActionCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.color,
    required this.isMobile,
    required this.panelColor,
    required this.textColor,
    this.isDark = true,
    required this.onTap,
  });

  @override
  State<ParallaxActionCard> createState() => _ParallaxActionCardState();
}

class _ParallaxActionCardState extends State<ParallaxActionCard> with SingleTickerProviderStateMixin {
  late AnimationController _anim;
  double rx = 0.0;
  double ry = 0.0;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 140));
  }

  @override
  void dispose() { _anim.dispose(); super.dispose(); }

  void _updateTilt(Offset pos, Size size) {
    setState(() {
      rx = (pos.dy - size.height / 2) / (size.height / 2) * -0.07;
      ry = (pos.dx - size.width / 2) / (size.width / 2) * 0.07;
      _hovered = true;
    });
  }

  void _resetTilt() => setState(() { rx = 0.0; ry = 0.0; _hovered = false; });

  @override
  Widget build(BuildContext context) {
    final rimColor = widget.isDark ? Colors.white : Colors.black;
    return MouseRegion(
      onHover: (e) {
        if (context.size != null) _updateTilt(e.localPosition, context.size!);
      },
      onExit: (_) => _resetTilt(),
      child: GestureDetector(
        onPanUpdate: (d) {
          if (context.size != null) _updateTilt(d.localPosition, context.size!);
        },
        onPanEnd: (_) => _resetTilt(),
        onTapDown: (_) => _anim.forward(),
        onTapUp: (_) { _anim.reverse(); _resetTilt(); widget.onTap(); },
        onTapCancel: () { _anim.reverse(); _resetTilt(); },
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.0, end: 0.94).animate(_anim),
          child: Transform(
            transform: Matrix4.identity()..setEntry(3, 2, 0.001)..rotateX(rx)..rotateY(ry),
            alignment: Alignment.center,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: widget.isMobile ? double.infinity : null,
                  padding: EdgeInsets.symmetric(vertical: widget.isMobile ? 24 : 32, horizontal: 22),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: _hovered
                          ? widget.color.withValues(alpha: 0.55)
                          : rimColor.withValues(alpha: widget.isDark ? 0.14 : 0.10),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: widget.color.withValues(alpha: _hovered ? 0.22 : 0.08),
                        blurRadius: _hovered ? 28 : 18,
                        spreadRadius: -4,
                      ),
                    ],
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        widget.color.withValues(alpha: widget.isDark ? 0.18 : 0.14),
                        widget.panelColor.withValues(alpha: widget.isDark ? 0.35 : 0.65),
                      ],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.color.withValues(alpha: 0.16),
                          border: Border.all(color: widget.color.withValues(alpha: 0.35)),
                        ),
                        child: Icon(widget.icon, size: 32, color: widget.color),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: widget.textColor, fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                      ),
                      if (widget.subtitle != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          widget.subtitle!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: widget.textColor.withValues(alpha: 0.55),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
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
      ),
    );
  }
}

class MagnifyingScrubBar extends StatefulWidget {
  final List<String>? labels;
  final List<IconData>? icons;
  final List<Widget Function(Color color)?>? customBuilders;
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
    this.customBuilders,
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
    Color glassBg = widget.isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.65);
    Color glassBorder = widget.isDark ? Colors.white.withValues(alpha: 0.14) : Colors.black.withValues(alpha: 0.08);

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
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            width: totalWidth + 10,
            height: widget.height + 8,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: glassBg,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: glassBorder, width: 1.0),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 16, offset: const Offset(0, 4))],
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
                        borderRadius: BorderRadius.circular(20),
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
                        color: widget.isDark ? Colors.white.withValues(alpha: 0.15) : Colors.black.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [BoxShadow(color: (widget.specificColors != null ? widget.specificColors![_hoveredIndex!] : widget.accentColor).withValues(alpha: 0.2), blurRadius: 10)],
                      ),
                    ),
                  ),
                Row(
                  children: List.generate(count, (i) {
                    bool isHovered = i == _hoveredIndex;
                    bool isSelected = i == widget.selectedIndex;
                    double scale = isHovered ? 1.28 : (isSelected ? 1.05 : 1.0);
                    Color activeColor = widget.specificColors != null ? widget.specificColors![i] : widget.accentColor;
                    Color inactiveColor = widget.isDark ? Colors.white60 : Colors.black54;
                    Color itemColor = isHovered || isSelected ? activeColor : inactiveColor;
                    final customBuilder = (widget.customBuilders != null && i < widget.customBuilders!.length)
                        ? widget.customBuilders![i]
                        : null;

                    return SizedBox(
                      width: widget.itemWidth,
                      child: Center(
                        child: AnimatedScale(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutBack,
                          scale: scale,
                          child: widget.labels != null
                              ? Text(widget.labels![i], style: TextStyle(color: itemColor, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1))
                              : (customBuilder != null
                                  ? customBuilder(itemColor)
                                  : Icon(widget.icons![i], color: itemColor, size: 20)),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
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
  String _hostIp = "";
  String _sessionOtp = "";

  bool _isJoining = false;
  String _pendingJoinOtp = "";
  String? _joinRejectReason;

  int _sessionSecondsRemaining = 3600;
  int _maxParticipants = 5; // Total people including host (2..10)
  int _selectedSessionMinutes = 60;
  String? _selectedSenderFilter;
  static const List<int> _sessionTimeOptions = [15, 30, 45, 60, 90, 120, 180];
  late final FixedExtentScrollController _peopleWheelCtrl = FixedExtentScrollController(initialItem: 3); // 5 people (index 5 - 2)
  late final FixedExtentScrollController _timeWheelCtrl = FixedExtentScrollController(initialItem: 3); // 60m
  Timer? _sessionTimer;

  String _formatSessionMinutes(int mins) {
    if (mins >= 60 && mins % 60 == 0) return "${mins ~/ 60}h";
    if (mins >= 60) return "${mins ~/ 60}h ${mins % 60}m";
    return "${mins}m";
  }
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

  // Trackpad mode
  bool _isTrackpadMode = false;
  String? _selectedTrackpadPeerIp;
  double _trackpadAccumX = 0.0;
  double _trackpadAccumY = 0.0;
  double _scrollAccumX = 0.0;
  double _scrollAccumY = 0.0;
  bool _trackpadSending = false;
  bool _trackpadScrollSending = false;
  bool _trackpadDragLocked = false;
  double _trackpadSensitivity = 1.8;

  String get _myPlatform => (Platform.isAndroid || Platform.isIOS) ? 'mobile' : 'desktop';

  List<Peer> get _trackpadTargetPeers {
    final desktops = _peers.values.where((p) => p.platform == 'desktop').toList();
    if (desktops.isNotEmpty) return desktops;
    return _peers.values.toList();
  }

  Peer? get _activeTrackpadPeer {
    if (_selectedTrackpadPeerIp != null && _peers.containsKey(_selectedTrackpadPeerIp)) {
      return _peers[_selectedTrackpadPeerIp];
    }
    final targets = _trackpadTargetPeers;
    if (targets.isNotEmpty) {
      _selectedTrackpadPeerIp = targets.first.ip;
      return targets.first;
    }
    return null;
  }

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
  static const MethodChannel _deepLinkChannel = MethodChannel('com.surya.synq/deeplink');

  Color get _bg => _isDarkMode ? const Color(0xFF080D18) : const Color(0xFFEEF2F8);
  Color get _panel => _isDarkMode ? const Color(0xFF101D32) : const Color(0xFFFFFFFF);
  Color get _text1 => _isDarkMode ? const Color(0xFFF5F7FA) : const Color(0xFF101D32);
  Color get _text2 => _isDarkMode ? const Color(0xFFA5B4C8) : const Color(0xFF5A687E);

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
    final savedName = prefs.getString('custom_device_name');
    if (savedName == null || savedName.trim().isEmpty || savedName == "Mobile Node" || savedName == "Desktop Node") {
      _myDeviceName = Platform.isAndroid || Platform.isIOS ? "Mobile" : "Desktop";
    } else {
      _myDeviceName = savedName;
    }
    _isDarkMode = prefs.getBool('is_dark_mode') ?? true;
    _autoSaveClipboard = prefs.getBool('auto_save_clipboard') ?? true;
    _nameCtrl.text = _myDeviceName;
    await _bootRustEngine();

    final initialIp = await _resolveBestLocalIp();
    if (initialIp != null) {
      _myIp = initialIp;
    }

    if (Platform.isAndroid) {
      await _setupDeepLinkHandling();
    }

    Future.delayed(const Duration(seconds: 4), _startAutoDiscovery);
  }

  Future<void> _setupDeepLinkHandling() async {
    _deepLinkChannel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLink' && call.arguments is String) {
        await _handleDeepLinkUri(call.arguments as String);
      }
    });
    try {
      final initialLink = await _deepLinkChannel.invokeMethod<String>('getInitialLink');
      if (initialLink != null && initialLink.isNotEmpty) {
        await _handleDeepLinkUri(initialLink);
      }
    } catch (e) {
      debugPrint("Deep link init error: $e");
    }
  }

  Future<void> _handleDeepLinkUri(String rawUri) async {
    final uri = Uri.tryParse(rawUri.trim());
    if (uri == null || uri.scheme != 'synq') return;
    final otp = uri.queryParameters['otp']?.trim() ?? '';
    final ip = uri.queryParameters['ip']?.trim();
    final port = int.tryParse(uri.queryParameters['port'] ?? '') ?? 4444;
    if (!RegExp(r'^\d{6}$').hasMatch(otp)) {
      _showMinimalAlert("❌ Invalid Synq join link.");
      return;
    }
    if (_currentScreen == AppScreen.chat) {
      _showMinimalAlert("⚠️ Leave the current session before joining another.");
      return;
    }
    if (!mounted) return;
    _closeAllDialogs();
    setState(() {
      _isHost = false;
      _isJoining = false;
      _joinPinCtrl.text = otp;
      _currentScreen = AppScreen.joinSetup;
    });
    await _attemptJoinWithOtp(otp, targetHostIp: ip, targetPort: port);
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

  Widget liquidGlassMorphism({required Widget child, double radius = 32, double opacity = 0.08, Color? glowColor}) {
    final bool dark = _isDarkMode;
    final Color tint = dark ? Colors.white : Colors.white;
    final Color rim = dark ? Colors.white : Colors.black;
    final double effectiveAlpha = dark ? opacity.clamp(0.05, 0.28) : (0.52 + opacity * 0.6).clamp(0.50, 0.85);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          if (glowColor != null)
            BoxShadow(color: glowColor.withValues(alpha: dark ? 0.18 : 0.14), blurRadius: 24, spreadRadius: -3),
          BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.28 : 0.08), blurRadius: 22, offset: const Offset(0, 8)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            decoration: BoxDecoration(
              color: tint.withValues(alpha: effectiveAlpha),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: glowColor != null
                    ? glowColor.withValues(alpha: dark ? 0.30 : 0.25)
                    : rim.withValues(alpha: dark ? 0.14 : 0.09),
                width: 1.0,
              ),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: dark ? 0.16 : 0.72),
                  (glowColor ?? tint).withValues(alpha: dark ? 0.03 : 0.22),
                ],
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
                  await _broadcastPeerList();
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
                  await _broadcastPeerList();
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

  String _platformBadgeLabel(String platform) {
    if (platform == 'desktop') return 'PC / Laptop';
    if (platform == 'mobile') return 'Mobile';
    return 'Device';
  }

  Widget _buildConnectedDeviceRow({
    required String name,
    required Color color,
    required bool isMe,
    required bool isHostDevice,
    required String platform,
    String? subtitleIp,
    VoidCallback? onTap,
  }) {
    final rowContent = Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          _buildAvatar(name: name, color: color, isHost: isHostDevice, size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: _text1, fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (isMe) ...[
                      const SizedBox(width: 6),
                      Text("(You)", style: TextStyle(color: _text2, fontSize: 11, fontWeight: FontWeight.w700)),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  "${isHostDevice ? 'Host' : _platformBadgeLabel(platform)}${subtitleIp != null && subtitleIp.isNotEmpty ? ' • $subtitleIp' : ''}",
                  style: TextStyle(color: _text2, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          if (isHostDevice)
            Icon(Icons.verified_user_rounded, size: 16, color: userColors[0])
          else if (onTap != null)
            Icon(Icons.more_horiz_rounded, size: 16, color: _text2),
        ],
      ),
    );
    return onTap != null ? BouncyCard(onTap: onTap, child: rowContent) : rowContent;
  }

  void _showUsersBubble({bool alignLeft = false}) {
    _closeAllDialogs();
    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black26,
      builder: (ctx) => Align(
        alignment: alignLeft ? Alignment.topLeft : Alignment.topRight,
        child: Padding(
          padding: EdgeInsets.only(top: 74, left: alignLeft ? 16 : 0, right: alignLeft ? 0 : 16),
          child: Material(
            color: Colors.transparent,
            child: liquidGlassMorphism(
              radius: 24,
              opacity: 0.22,
              glowColor: _myColor,
              child: Container(
                width: 280,
                constraints: const BoxConstraints(maxHeight: 380),
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text("Active People", style: TextStyle(color: _text1, fontSize: 13, fontWeight: FontWeight.w900)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: _myColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text("${_peers.length + 1}/5", style: TextStyle(color: _myColor, fontSize: 11, fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildConnectedDeviceRow(
                              name: _myDeviceName,
                              color: _myColor,
                              isMe: true,
                              isHostDevice: _isHost,
                              platform: _myPlatform,
                              subtitleIp: _myIp,
                            ),
                            ..._peers.values.map((peer) => _buildConnectedDeviceRow(
                              name: peer.name,
                              color: peer.color,
                              isMe: false,
                              isHostDevice: !_isHost && (peer.isHost || peer.ip == _hostIp || peer.name == _hostName),
                              platform: peer.platform,
                              subtitleIp: peer.ip,
                              onTap: _isHost
                                  ? () {
                                      Navigator.pop(ctx);
                                      _showKickDialog(peer);
                                    }
                                  : null,
                            )),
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
                    GestureDetector(
                      onTap: _sessionOtp.isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(ClipboardData(text: _sessionOtp));
                              if (ctx.mounted) Navigator.pop(ctx);
                              _showMinimalAlert("✅ OTP copied: $_sessionOtp");
                            },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _sessionOtp.isNotEmpty ? _sessionOtp : "------",
                            style: TextStyle(color: userColors[0], fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 4),
                          ),
                          if (_sessionOtp.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Icon(Icons.copy_rounded, size: 16, color: _text2),
                          ],
                        ],
                      ),
                    ),
                    if (_isHost) ...[
                      const SizedBox(height: 12),
                      BouncyCard(
                        onTap: () {
                          Navigator.pop(ctx);
                          _showQrDialog();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: userColors[0].withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: userColors[0].withValues(alpha: 0.5)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.qr_code_rounded, size: 16, color: userColors[0]),
                              const SizedBox(width: 6),
                              Text("Show QR Code", style: TextStyle(color: userColors[0], fontSize: 12, fontWeight: FontWeight.w800)),
                            ],
                          ),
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
    );
  }

  void _showTrackpadDevicePicker({bool enableAfterPick = false}) {
    final targets = _trackpadTargetPeers;
    if (targets.isEmpty) {
      _showMinimalAlert("⚠️ Connect to a PC/Laptop first.");
      return;
    }
    _closeAllDialogs();
    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black38,
      builder: (ctx) => Center(
        child: Material(
          color: Colors.transparent,
          child: liquidGlassMorphism(
            radius: 28,
            opacity: 0.22,
            glowColor: _myColor,
            child: Container(
              width: 310,
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.laptop_mac_rounded, color: _myColor, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text("Select Trackpad Target", style: TextStyle(color: _text1, fontSize: 16, fontWeight: FontWeight.w900)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text("Choose which PC or laptop to control.", style: TextStyle(color: _text2, fontSize: 12)),
                  const SizedBox(height: 16),
                  ...targets.map((peer) {
                    final isSelected = _selectedTrackpadPeerIp == peer.ip;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: BouncyCard(
                        onTap: () {
                          Navigator.pop(ctx);
                          setState(() {
                            _selectedTrackpadPeerIp = peer.ip;
                            if (enableAfterPick) {
                              _isTrackpadMode = true;
                              _trackpadAccumX = 0.0;
                              _trackpadAccumY = 0.0;
                              _scrollAccumX = 0.0;
                              _scrollAccumY = 0.0;
                            }
                          });
                          _showMinimalAlert("🖱️ Controlling ${peer.name}");
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? peer.color.withValues(alpha: 0.20)
                                : (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected ? peer.color.withValues(alpha: 0.6) : (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.08),
                            ),
                          ),
                          child: Row(
                            children: [
                              _buildAvatar(name: peer.name, color: peer.color, isHost: peer.isHost, size: 32),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(peer.name, style: TextStyle(color: _text1, fontSize: 14, fontWeight: FontWeight.w800)),
                                    Text("${_platformBadgeLabel(peer.platform)} • ${peer.ip}", style: TextStyle(color: _text2, fontSize: 11)),
                                  ],
                                ),
                              ),
                              Icon(
                                isSelected ? Icons.check_circle_rounded : Icons.arrow_forward_ios_rounded,
                                size: 16,
                                color: isSelected ? peer.color : _text2,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _toggleTrackpadMode() {
    if (_isTrackpadMode) {
      setState(() {
        _isTrackpadMode = false;
        if (_trackpadDragLocked) {
          _trackpadDragLocked = false;
          _sendTrackpadClick(0, 0, 12);
        }
      });
      _showMinimalAlert("🖱️ Trackpad mode disabled.");
      return;
    }

    final targets = _trackpadTargetPeers;
    if (targets.length > 1) {
      _showTrackpadDevicePicker(enableAfterPick: true);
      return;
    }

    setState(() {
      _selectedTrackpadPeerIp = targets.isNotEmpty ? targets.first.ip : null;
      _isTrackpadMode = true;
      _trackpadAccumX = 0.0;
      _trackpadAccumY = 0.0;
      _scrollAccumX = 0.0;
      _scrollAccumY = 0.0;
    });
    _showMinimalAlert(targets.isNotEmpty
        ? "🖱️ Controlling ${targets.first.name}"
        : "🖱️ Trackpad mode enabled.");
  }

  String _sortLabel(MsgType? filter) {
    if (filter == MsgType.text) return "TEXT";
    if (filter == MsgType.file) return "FILE";
    if (filter == MsgType.code) return "CODE";
    return "ALL";
  }

  void _showOreoMenu() {
    _closeAllDialogs();
    bool sortExpanded = true;
    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black26,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMenuState) => Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.only(top: 72, right: 16),
            child: Material(
              color: Colors.transparent,
              child: liquidGlassMorphism(
                radius: 24,
                opacity: 0.22,
                glowColor: _myColor,
                child: Container(
                  width: 260,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Total Persons button
                      BouncyCard(
                        onTap: () {
                          Navigator.pop(ctx);
                          _showUsersBubble();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.people_alt_rounded, size: 18, color: userColors[1]),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text("Active People", style: TextStyle(color: _text1, fontSize: 13, fontWeight: FontWeight.w800)),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: userColors[1].withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text("${_peers.length + 1}/5", style: TextStyle(color: userColors[1], fontSize: 11, fontWeight: FontWeight.w900)),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Clipboard Auto-Save toggle
                      BouncyCard(
                        onTap: () async {
                          setState(() => _autoSaveClipboard = !_autoSaveClipboard);
                          setMenuState(() {});
                          final p = await SharedPreferences.getInstance();
                          p.setBool('auto_save_clipboard', _autoSaveClipboard);
                          _showMinimalAlert(_autoSaveClipboard ? "📋 Clipboard auto-save enabled" : "📋 Clipboard auto-save disabled");
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.content_copy_rounded, size: 18, color: userColors[3]),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text("Clipboard", style: TextStyle(color: _text1, fontSize: 13, fontWeight: FontWeight.w800)),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: (_autoSaveClipboard ? userColors[3] : _text2).withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  _autoSaveClipboard ? "ON" : "OFF",
                                  style: TextStyle(color: _autoSaveClipboard ? userColors[3] : _text2, fontSize: 11, fontWeight: FontWeight.w900),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Sort button with sorting type inside
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _myColor.withValues(alpha: 0.25)),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setMenuState(() => sortExpanded = !sortExpanded),
                              child: Row(
                                children: [
                                  Icon(Icons.sort_rounded, size: 18, color: _myColor),
                                  const SizedBox(width: 10),
                                  Text("Sort", style: TextStyle(color: _text1, fontSize: 13, fontWeight: FontWeight.w800)),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: _myColor.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      _sortLabel(_currentFilter),
                                      style: TextStyle(color: _myColor, fontSize: 11, fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (sortExpanded) ...[
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  for (final entry in <(String, MsgType?)>[
                                    ("ALL", null),
                                    ("TEXT", MsgType.text),
                                    ("FILE", MsgType.file),
                                    ("CODE", MsgType.code),
                                  ])
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () {
                                          setState(() => _currentFilter = entry.$2);
                                          setMenuState(() {});
                                        },
                                        child: Container(
                                          margin: const EdgeInsets.symmetric(horizontal: 2),
                                          padding: const EdgeInsets.symmetric(vertical: 6),
                                          decoration: BoxDecoration(
                                            color: _currentFilter == entry.$2
                                                ? _myColor.withValues(alpha: 0.25)
                                                : Colors.transparent,
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(
                                              color: _currentFilter == entry.$2
                                                  ? _myColor.withValues(alpha: 0.6)
                                                  : (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.1),
                                            ),
                                          ),
                                          child: Text(
                                            entry.$1,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: _currentFilter == entry.$2 ? _myColor : _text2,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Theme toggle
                      BouncyCard(
                        onTap: () async {
                          setState(() => _isDarkMode = !_isDarkMode);
                          setMenuState(() {});
                          final p = await SharedPreferences.getInstance();
                          p.setBool('is_dark_mode', _isDarkMode);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Icon(_isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded, size: 18, color: userColors[2]),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(_isDarkMode ? "Dark Theme" : "Light Theme", style: TextStyle(color: _text1, fontSize: 13, fontWeight: FontWeight.w800)),
                              ),
                              Icon(Icons.swap_horiz_rounded, size: 16, color: _text2),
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

  Future<void> _submitHostAction() async {
    if (_sessionNameCtrl.text.trim().isNotEmpty) {
      FocusScope.of(context).unfocus();
      final resolvedIp = await _resolveBestLocalIp();
      if (resolvedIp != null) {
        _myIp = resolvedIp;
      }
      final newOtp = (100000 + Random().nextInt(900000)).toString();
      if (!mounted) return;
      setState(() {
        _peers.clear();
        _messages.clear();
        _selectedRecipients.clear();
        _sessionName = _sessionNameCtrl.text.trim();
        _hostName = _myDeviceName;
        _sessionOtp = newOtp;
        _currentScreen = AppScreen.chat;
        _sessionSecondsRemaining = _selectedSessionMinutes * 60;
      });
      _startTimers();
      _showInitialDialogs();
      Future.delayed(const Duration(milliseconds: 500), _checkClipboardForDraft);
      Future.delayed(const Duration(milliseconds: 800), () {
        if (mounted && _isHost && _currentScreen == AppScreen.chat) {
          _showQrDialog();
        }
      });
    } else {
      _showMinimalAlert("⚠️ Please enter a session name");
    }
  }

  Future<void> _showQrDialog() async {
    if (!_isHost) return;
    if (_myIp.isEmpty) {
      final resolved = await _resolveBestLocalIp();
      if (resolved != null) {
        _myIp = resolved;
      }
    }
    if (!mounted) return;
    if (_myIp.isEmpty) {
      _showMinimalAlert("⚠️ Connect to Wi-Fi/LAN to share QR code. Session OTP: $_sessionOtp");
      return;
    }

    // QR payload: synq://join?ip=X.X.X.X&port=4444&otp=123456&name=SessionName
    final qrData = 'synq://join?ip=$_myIp&port=4444&otp=$_sessionOtp&name=${Uri.encodeComponent(_sessionName)}';

    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.58),
      builder: (ctx) => Center(
        child: Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 368),
              child: liquidGlassMorphism(
                radius: 32,
                opacity: 0.14,
                glowColor: userColors[0],
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Top status row + close button
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: userColors[0].withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(100),
                              border: Border.all(color: userColors[0].withValues(alpha: 0.45)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF00E676),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  "LIVE SESSION",
                                  style: TextStyle(color: _text1, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.0),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => Navigator.pop(ctx),
                            icon: Icon(Icons.close_rounded, color: _text2, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // Session title & subtitle
                      Text(
                        _sessionName.isNotEmpty ? _sessionName : "Scan to Join",
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: _text1, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -0.4),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        "Scan with Synq on nearby devices",
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _text2, fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      // Metadata pills (max people + duration)
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(100),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.group_rounded, color: userColors[0], size: 13),
                                const SizedBox(width: 5),
                                Text("Max $_maxParticipants", style: TextStyle(color: _text1, fontSize: 11, fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(100),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.timer_outlined, color: userColors[0], size: 13),
                                const SizedBox(width: 5),
                                Text(
                                  _selectedSessionMinutes >= 60
                                      ? "${_selectedSessionMinutes ~/ 60}${_selectedSessionMinutes % 60 == 0 ? 'h' : '.5h'}"
                                      : "${_selectedSessionMinutes}m",
                                  style: TextStyle(color: _text1, fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      // Clean framed QR card
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: userColors[0].withValues(alpha: 0.25),
                              blurRadius: 24,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: QrImageView(
                          data: qrData,
                          version: QrVersions.auto,
                          size: 200.0,
                          backgroundColor: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 18),
                      // OTP Pill with one-tap copy
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: userColors[0].withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: userColors[0].withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "ONE-TIME PASSCODE",
                                  style: TextStyle(color: _text2, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.0),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _sessionOtp,
                                  style: TextStyle(color: _text1, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 5),
                                ),
                              ],
                            ),
                            IconButton(
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: _sessionOtp));
                                _showMinimalAlert("✅ OTP copied to clipboard");
                              },
                              style: IconButton.styleFrom(
                                backgroundColor: userColors[0].withValues(alpha: 0.2),
                              ),
                              icon: Icon(Icons.copy_rounded, color: _text1, size: 18),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      // Modern primary button
                      BouncyCard(
                        onTap: () => Navigator.pop(ctx),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [userColors[0], const Color(0xFF00C8FF)],
                            ),
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: userColors[0].withValues(alpha: 0.35),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: const Text(
                            "Done",
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _broadcastPeerList() async {
    if (!_isHost || _peers.isEmpty) return;
    final List<String> entries = [
      "$_myIp~${_myDeviceName.replaceAll('~', ' ').replaceAll(';', ' ').replaceAll('|', ' ')}~0~$_myPlatform~1",
    ];
    for (final peer in _peers.values) {
      final idx = userColors.indexOf(peer.color);
      final colorIdx = idx >= 0 ? idx : 1;
      final cleanName = peer.name.replaceAll('~', ' ').replaceAll(';', ' ').replaceAll('|', ' ');
      entries.add("${peer.ip}~$cleanName~$colorIdx~${peer.platform}~0");
    }
    final payload = await encryptText(plaintext: "CMD|PEER_LIST|${entries.join(';')}");
    for (final ip in _peers.keys.toList()) {
      try {
        await sendPing(ip: ip, port: 4444, payload: payload);
      } catch (_) {}
    }
  }

  Future<void> _bootRustEngine() async {
    try {
      await getEngineStatus();
      final serverStatus = await startServer(port: 4444);
      debugPrint("Synq server status: $serverStatus");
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

          // Handle trackpad events from network
          if (event.startsWith("TRACKPAD_MOVE|")) {
            if (Platform.isWindows || Platform.isMacOS) {
              var parts = event.split("|");
              if (parts.length >= 3) {
                int dx = int.tryParse(parts[1]) ?? 0;
                int dy = int.tryParse(parts[2]) ?? 0;
                if (dx != 0 || dy != 0) {
                  await simulateTrackpadMove(dx: dx, dy: dy);
                }
              }
            }
            continue;
          }

          if (event.startsWith("TRACKPAD_CLICK_EV|")) {
            if (Platform.isWindows || Platform.isMacOS) {
              var parts = event.split("|");
              if (parts.length >= 4) {
                int x = int.tryParse(parts[1]) ?? 0;
                int y = int.tryParse(parts[2]) ?? 0;
                int button = int.tryParse(parts[3]) ?? 1;
                await simulateTrackpadClick(x: x, y: y, button: button);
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
                final joinerIp = parts[1];
                final submittedOtp = parts[2];
                final joinerName = parts[3];
                final hostReplyIp = (parts.length >= 5 && parts[4].isNotEmpty) ? parts[4] : _myIp;
                final joinerPlatform = (parts.length >= 6 && parts[5].isNotEmpty) ? parts[5] : 'unknown';

                if (_blockedIps.contains(joinerIp)) {
                  final rej = await encryptText(plaintext: "SYNQ_OTP_ACK|$hostReplyIp|BLOCKED");
                  await sendPing(ip: joinerIp, port: 4444, payload: rej);
                  continue;
                }

                if (_sessionOtp.isNotEmpty && submittedOtp == _sessionOtp) {
                  if (_peers.containsKey(joinerIp)) {
                    final existingPeer = _peers[joinerIp]!;
                    final existingIndex = userColors.indexOf(existingPeer.color);
                    final colorIdx = existingIndex >= 0 ? existingIndex : 1;
                    setState(() {
                      existingPeer.name = joinerName;
                      existingPeer.platform = joinerPlatform;
                      existingPeer.lastHeartbeat = DateTime.now();
                    });
                    final ack = await encryptText(plaintext: "SYNQ_OTP_ACK|$hostReplyIp|SUCCESS|$_sessionName|$_myDeviceName|$colorIdx|$_sessionSecondsRemaining|$_myPlatform|$joinerIp");
                    await sendPing(ip: joinerIp, port: 4444, payload: ack);
                    await _broadcastPeerList();
                  } else if (_peers.length < (_maxParticipants - 1)) {
                    int newIndex = _peers.length + 1;
                    Color assigned = userColors[newIndex % userColors.length];

                    setState(() {
                      _peers[joinerIp] = Peer(
                        ip: joinerIp,
                        name: joinerName,
                        color: assigned,
                        lastHeartbeat: DateTime.now(),
                        platform: joinerPlatform,
                        isHost: false,
                      );
                    });

                    final ack = await encryptText(plaintext: "SYNQ_OTP_ACK|$hostReplyIp|SUCCESS|$_sessionName|$_myDeviceName|$newIndex|$_sessionSecondsRemaining|$_myPlatform|$joinerIp");
                    await sendPing(ip: joinerIp, port: 4444, payload: ack);
                    await _broadcastPeerList();
                    _addSystemMessage("$joinerName joined the session.");
                  } else {
                    final rej = await encryptText(plaintext: "SYNQ_OTP_ACK|$hostReplyIp|FULL|$_maxParticipants");
                    await sendPing(ip: joinerIp, port: 4444, payload: rej);
                  }
                } else {
                  final rej = await encryptText(plaintext: "SYNQ_OTP_ACK|$hostReplyIp|FAIL");
                  await sendPing(ip: joinerIp, port: 4444, payload: rej);
                }
              }
            } else if (parts[0] == "SYNQ_OTP_ACK") {
              if (_currentScreen == AppScreen.joinSetup && parts.length >= 3) {
                if (parts[2] == "SUCCESS" && parts.length >= 7) {
                  scaffoldMessengerKey.currentState?.hideCurrentSnackBar();
                  _sessionName = parts[3];
                  _hostName = parts[4];
                  _hostIp = parts[1];
                  int assignedColorIndex = int.tryParse(parts[5]) ?? 1;
                  int syncedTime = int.tryParse(parts[6]) ?? 3600;
                  final hostPlatform = (parts.length >= 8 && parts[7].isNotEmpty) ? parts[7] : 'unknown';
                  if (parts.length >= 9 && parts[8].isNotEmpty && parts[8] != "127.0.0.1") {
                    _myIp = parts[8];
                  }

                  setState(() {
                    _peers[parts[1]] = Peer(
                      ip: parts[1],
                      name: _hostName,
                      color: userColors[0],
                      lastHeartbeat: DateTime.now(),
                      platform: hostPlatform,
                      isHost: true,
                    );
                    _myColor = userColors[assignedColorIndex % userColors.length];
                    _sessionOtp = _pendingJoinOtp;
                    _sessionSecondsRemaining = syncedTime;
                    _currentScreen = AppScreen.chat;
                    _isJoining = false;
                    _joinRejectReason = null;
                  });

                  _startTimers();
                  _showInitialDialogs();
                  Future.delayed(const Duration(milliseconds: 500), _checkClipboardForDraft);
                } else if (parts[2] == "BLOCKED") {
                  setState(() {
                    _joinRejectReason = "🚫 You have been blocked by the host.";
                    _isJoining = false;
                  });
                } else if (parts[2] == "FULL") {
                  final maxCap = parts.length >= 4 ? (int.tryParse(parts[3]) ?? 10) : 10;
                  setState(() {
                    _joinRejectReason = "❌ Session is full (max $maxCap people).";
                    _isJoining = false;
                  });
                } else if (parts[2] == "FAIL") {
                  setState(() {
                    _joinRejectReason = "❌ Invalid OTP. Please check the code and try again.";
                  });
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
                    await _broadcastPeerList();
                 }
              } else if (parts[1] == "PEER_LIST" && !_isHost && parts.length >= 3) {
                final rawList = parts.sublist(2).join("|");
                final items = rawList.split(";");
                final Set<String> activeIps = {};
                setState(() {
                  for (final item in items) {
                    final fields = item.split("~");
                    if (fields.length < 5) continue;
                    final ip = fields[0];
                    final name = fields[1];
                    final colorIdx = int.tryParse(fields[2]) ?? 1;
                    final platform = fields[3];
                    final isPeerHost = fields[4] == "1";
                    if (ip.isEmpty || ip == _myIp) continue;
                    activeIps.add(ip);
                    if (isPeerHost) _hostIp = ip;
                    if (_peers.containsKey(ip)) {
                      _peers[ip]!.name = name;
                      _peers[ip]!.platform = platform;
                      _peers[ip]!.isHost = isPeerHost;
                      _peers[ip]!.lastHeartbeat = DateTime.now();
                    } else {
                      _peers[ip] = Peer(
                        ip: ip,
                        name: name,
                        color: userColors[colorIdx % userColors.length],
                        lastHeartbeat: DateTime.now(),
                        platform: platform,
                        isHost: isPeerHost,
                      );
                    }
                  }
                  _peers.removeWhere((ip, peer) => !activeIps.contains(ip) && ip != _hostIp);
                  if (_selectedTrackpadPeerIp != null && !_peers.containsKey(_selectedTrackpadPeerIp)) {
                    _selectedTrackpadPeerIp = null;
                  }
                });
              } else if (parts[1] == "PING") {
                if (parts.length >= 4) {
                   String senderIp = parts[2];
                   if (_peers.containsKey(senderIp)) {
                     setState(() {
                       _peers[senderIp]!.name = parts[3];
                       if (parts.length >= 5 && parts[4].isNotEmpty) {
                         _peers[senderIp]!.platform = parts[4];
                       }
                       _peers[senderIp]!.lastHeartbeat = DateTime.now();
                     });
                   }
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

            String senderN = "Person";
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
      final payload = await encryptText(plaintext: "CMD|PING|$_myIp|$_myDeviceName|$_myPlatform");
      List<String> deadPeers = [];
      for (var entry in _peers.entries) {
        if (DateTime.now().difference(entry.value.lastHeartbeat).inSeconds > 40) { deadPeers.add(entry.key); }
        else { await sendPing(ip: entry.key, port: 4444, payload: payload); }
      }
      if (deadPeers.isNotEmpty) {
        bool shouldDisconnect = false;
        setState(() {
          for (var ip in deadPeers) {
            final peer = _peers[ip];
            if (!_isHost && (ip == _hostIp || (peer?.isHost ?? false))) {
              shouldDisconnect = true;
              break;
            }
            if (peer != null) {
              _addSystemMessage("${peer.name} is out of range.");
            }
            _peers.remove(ip);
            if (_selectedTrackpadPeerIp == ip) {
              _selectedTrackpadPeerIp = null;
            }
          }
        });
        if (shouldDisconnect) {
          _gracefulDisconnect("Host went out of range. Disconnected.");
          return;
        }
        if (_isHost) {
          await _broadcastPeerList();
        }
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
                        setState(() {
                          _peers.clear();
                          _messages.clear();
                          _blockedIps.clear();
                          _selectedRecipients.clear();
                          _sessionOtp = "";
                          _sessionName = "";
                          _hostName = "";
                          _hostIp = "";
                          _isHost = false;
                          _isJoining = false;
                          _isTrackpadMode = false;
                          _selectedTrackpadPeerIp = null;
                          _pendingJoinOtp = "";
                          _joinRejectReason = null;
                          _currentScreen = AppScreen.entry;
                        });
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

  bool _isPrivateLanIp(String ip) {
    if (ip == "127.0.0.1" || ip.startsWith("169.254.")) return false;
    if (ip.startsWith("192.168.") || ip.startsWith("10.")) return true;
    if (ip.startsWith("172.")) {
      final parts = ip.split('.');
      if (parts.length == 4) {
        final second = int.tryParse(parts[1]) ?? -1;
        return second >= 16 && second <= 31;
      }
    }
    return false;
  }

  bool _isVirtualInterface(String name) {
    final lower = name.toLowerCase();
    return lower.contains('vethernet') ||
        lower.contains('wsl') ||
        lower.contains('hyper-v') ||
        lower.contains('virtualbox') ||
        lower.contains('vbox') ||
        lower.contains('vmware') ||
        lower.contains('docker') ||
        lower.contains('podman') ||
        lower.contains('tailscale') ||
        lower.contains('zerotier') ||
        lower.contains('hamachi') ||
        lower.contains('npcap') ||
        lower.contains('loopback') ||
        lower.contains('bluetooth') ||
        lower.contains('rmnet') ||
        lower.contains('ccmni') ||
        lower.contains('pdp') ||
        lower.contains('wwan') ||
        lower.contains('clat') ||
        lower.startsWith('tun') ||
        lower.startsWith('tap') ||
        lower.startsWith('utun') ||
        lower.startsWith('wg');
  }

  bool _isHotspotOrWifiInterface(String name) {
    final lower = name.toLowerCase();
    return lower.contains('ap') ||
        lower.contains('swlan') ||
        lower.contains('softap') ||
        lower.contains('wlan') ||
        lower.contains('wi-fi') ||
        lower.contains('wifi') ||
        lower.contains('rndis') ||
        lower.contains('local area connection');
  }

  Future<List<String>> _getLocalLanIps() async {
    final List<String> candidates = [];
    String? wifiIp;
    try {
      wifiIp = await NetworkInfo().getWifiIP();
    } catch (e) {
      debugPrint("getWifiIP error: $e");
    }

    final List<String> hotspotWifiIps = [];
    final List<String> otherPhysicalIps = [];
    final List<String> virtualIps = [];

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        final isVirt = _isVirtualInterface(iface.name);
        final isHotspotOrWifi = !isVirt && _isHotspotOrWifiInterface(iface.name);
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (!_isPrivateLanIp(ip)) continue;
          if (isVirt) {
            if (!virtualIps.contains(ip)) virtualIps.add(ip);
          } else if (isHotspotOrWifi) {
            if (!hotspotWifiIps.contains(ip)) hotspotWifiIps.add(ip);
          } else {
            if (!otherPhysicalIps.contains(ip)) otherPhysicalIps.add(ip);
          }
        }
      }
    } catch (e) {
      debugPrint("NetworkInterface.list error: $e");
    }

    // Prefer 192.168.* over 10.* / 172.* so hotspot/LAN IPs rank ahead of carrier/VPN IPs
    int ipPriority(String ip) => ip.startsWith('192.168.') ? 0 : (ip.startsWith('172.') ? 1 : 2);
    hotspotWifiIps.sort((a, b) => ipPriority(a).compareTo(ipPriority(b)));
    otherPhysicalIps.sort((a, b) => ipPriority(a).compareTo(ipPriority(b)));

    if (wifiIp != null && _isPrivateLanIp(wifiIp) && !virtualIps.contains(wifiIp)) {
      candidates.add(wifiIp);
    }
    for (final ip in hotspotWifiIps) {
      if (!candidates.contains(ip)) candidates.add(ip);
    }
    for (final ip in otherPhysicalIps) {
      if (!candidates.contains(ip)) candidates.add(ip);
    }
    if (candidates.isEmpty) {
      if (wifiIp != null && wifiIp != "127.0.0.1" && !candidates.contains(wifiIp)) {
        candidates.add(wifiIp);
      }
      for (final ip in virtualIps) {
        if (!candidates.contains(ip)) candidates.add(ip);
      }
    }
    return candidates;
  }

  Future<List<String>> _getArpPeerIps() async {
    final List<String> arpIps = [];
    if (!Platform.isAndroid && !Platform.isLinux) return arpIps;
    try {
      final arpFile = File('/proc/net/arp');
      if (await arpFile.exists()) {
        final lines = await arpFile.readAsLines();
        for (final line in lines.skip(1)) {
          final cols = line.trim().split(RegExp(r'\s+'));
          if (cols.length >= 6) {
            final ip = cols[0];
            final flags = cols[2];
            if (flags != '0x0' && _isPrivateLanIp(ip) && !arpIps.contains(ip)) {
              arpIps.add(ip);
            }
          }
        }
      }
    } catch (e) {
      debugPrint("ARP read error: $e");
    }
    return arpIps;
  }

  Future<String?> _resolveBestLocalIp() async {
    final ips = await _getLocalLanIps();
    return ips.isNotEmpty ? ips.first : null;
  }

  Future<void> _startAutoDiscovery() async {
    final resolvedIp = await _resolveBestLocalIp();
    if (resolvedIp != null) {
      _myIp = resolvedIp;
    }

    Timer.periodic(const Duration(seconds: 10), (timer) async {
      if (_isScanning || _currentScreen == AppScreen.chat) { return; }
      if (_myIp.isEmpty) {
        final ip = await _resolveBestLocalIp();
        if (ip != null) _myIp = ip;
      }
      if (_myIp.isEmpty) { return; }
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
    if (RegExp(r'^\d{6}$').hasMatch(enteredOtp)) {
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

    // Request camera permission (handle permanent denial gracefully on newer Android versions)
    var cameraPermission = await Permission.camera.status;
    if (!cameraPermission.isGranted) {
      cameraPermission = await Permission.camera.request();
    }
    if (cameraPermission.isPermanentlyDenied || cameraPermission.isRestricted) {
      _showMinimalAlert("❌ Camera access blocked. Please allow Camera in App Settings.");
      await openAppSettings();
      return;
    }
    if (!cameraPermission.isGranted) {
      _showMinimalAlert("❌ Camera permission required for QR scanning");
      return;
    }

    // Navigate to QR scanner page
    if (!mounted) return;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _QrScannerScreen(
          onScan: (String otp, String? ip, int port) {
            _joinPinCtrl.text = otp;
            Navigator.pop(context);
            _attemptJoinWithOtp(otp, targetHostIp: ip, targetPort: port);
          },
        ),
      ),
    );
  }

  Future<void> _attemptJoinWithOtp(String otp, {String? targetHostIp, int targetPort = 4444}) async {
    if (_isJoining) return;
    setState(() {
      _isJoining = true;
      _pendingJoinOtp = otp;
      _joinRejectReason = null;
    });
    _showMinimalAlert(targetHostIp != null && targetHostIp.isNotEmpty
        ? "🔗 Connecting to host..."
        : "🔍 Scanning network for session...");

    final localIps = await _getLocalLanIps();
    final arpIps = await _getArpPeerIps();
    if (localIps.isEmpty && (targetHostIp == null || targetHostIp.isEmpty) && arpIps.isEmpty) {
      _showMinimalAlert("❌ No Wi-Fi, Hotspot, or LAN connection detected.");
      if (mounted) setState(() => _isJoining = false);
      return;
    }

    String pickLocalIpForTarget(String targetIp) {
      if (localIps.isEmpty) return "";
      final idx = targetIp.lastIndexOf('.');
      if (idx > 0) {
        final targetSubnet = targetIp.substring(0, idx + 1);
        for (final ip in localIps) {
          if (ip.startsWith(targetSubnet)) return ip;
        }
      }
      return localIps.first;
    }

    if (localIps.isNotEmpty) {
      _myIp = localIps.first;
    }

    // Fast path 1: if QR code provided host IP & port, connect directly first
    if (targetHostIp != null && targetHostIp.isNotEmpty) {
      final matchingLocalIp = pickLocalIpForTarget(targetHostIp);
      if (matchingLocalIp.isNotEmpty) _myIp = matchingLocalIp;
      final directPayload = await encryptText(plaintext: "SYNQ_OTP|$matchingLocalIp|$otp|$_myDeviceName|$targetHostIp|$_myPlatform");
      final directResult = await sendPing(ip: targetHostIp, port: targetPort, payload: directPayload);
      if (directResult == "Success") {
        int directWait = 0;
        while (_currentScreen == AppScreen.joinSetup && _joinRejectReason == null && directWait < 25) {
          await Future.delayed(const Duration(milliseconds: 100));
          directWait++;
        }
        if (!mounted || _currentScreen != AppScreen.joinSetup) return;
        if (_joinRejectReason != null) {
          _showMinimalAlert(_joinRejectReason!);
          setState(() => _isJoining = false);
          return;
        }
      }
    }

    // Fast path 2: probe any ARP-cached hotspot/LAN peers immediately
    if (arpIps.isNotEmpty) {
      final List<Future> arpBatch = [];
      for (final arpIp in arpIps) {
        if (arpIp == targetHostIp || localIps.contains(arpIp)) continue;
        final matchingLocalIp = pickLocalIpForTarget(arpIp);
        arpBatch.add(
          Socket.connect(arpIp, 4444, timeout: const Duration(milliseconds: 400)).then((socket) async {
            socket.destroy();
            if (_currentScreen != AppScreen.joinSetup) return;
            if (matchingLocalIp.isNotEmpty) _myIp = matchingLocalIp;
            final arpPayload = await encryptText(plaintext: "SYNQ_OTP|$matchingLocalIp|$otp|$_myDeviceName|$arpIp|$_myPlatform");
            await sendPing(ip: arpIp, port: 4444, payload: arpPayload);
          }).catchError((_) {}),
        );
      }
      await Future.wait(arpBatch);
      if (!mounted || _currentScreen != AppScreen.joinSetup) return;
    }

    // Fallback or manual OTP path: scan candidate local subnets (plus common hotspot subnets if needed)
    final Map<String, String> subnetToLocalIp = {};
    for (final ip in localIps) {
      final dot = ip.lastIndexOf('.');
      if (dot > 0) {
        final subnet = ip.substring(0, dot + 1);
        subnetToLocalIp.putIfAbsent(subnet, () => ip);
      }
    }
    for (final arpIp in arpIps) {
      final dot = arpIp.lastIndexOf('.');
      if (dot > 0) {
        final subnet = arpIp.substring(0, dot + 1);
        subnetToLocalIp.putIfAbsent(subnet, () => pickLocalIpForTarget(arpIp));
      }
    }
    if (subnetToLocalIp.isEmpty) {
      subnetToLocalIp['192.168.43.'] = '';
      subnetToLocalIp['192.168.137.'] = '';
    }

    for (final entry in subnetToLocalIp.entries) {
      final subnet = entry.key;
      final localIpForSubnet = entry.value;

      for (int i = 1; i <= 254; i += 32) {
        if (!mounted || _currentScreen != AppScreen.joinSetup) { return; }
        if (_joinRejectReason != null) { break; }
        List<Future> batch = [];
        for (int j = i; j < i + 32 && j <= 254; j++) {
          String targetIp = "$subnet$j";
          if (targetIp == localIpForSubnet) { continue; }
          batch.add(
            Socket.connect(targetIp, 4444, timeout: const Duration(milliseconds: 350)).then((socket) async {
              socket.destroy();
              if (_currentScreen != AppScreen.joinSetup) return;
              if (localIpForSubnet.isNotEmpty) _myIp = localIpForSubnet;
              final targetedPayload = await encryptText(plaintext: "SYNQ_OTP|$localIpForSubnet|$otp|$_myDeviceName|$targetIp|$_myPlatform");
              await sendPing(ip: targetIp, port: 4444, payload: targetedPayload);
            }).catchError((_) {})
          );
        }
        await Future.wait(batch);
        await Future.delayed(const Duration(milliseconds: 10));
        if (_currentScreen != AppScreen.joinSetup || _joinRejectReason != null) { break; }
      }
      if (_currentScreen != AppScreen.joinSetup || _joinRejectReason != null) { break; }
    }

    // Fast path 3: adjacent /24 subnet discovery (e.g. campus/office Wi-Fi where
    // devices share the same SSID on 10.101.17.x and 10.101.18.x).
    if (mounted && _currentScreen == AppScreen.joinSetup && _joinRejectReason == null && localIps.isNotEmpty) {
      final List<String> adjacentSubnets = [];
      final Set<String> exactHostCandidates = {};
      for (final ip in localIps) {
        final octets = ip.split('.');
        if (octets.length != 4) continue;
        final o0 = int.tryParse(octets[0]);
        final o1 = int.tryParse(octets[1]);
        final o2 = int.tryParse(octets[2]);
        final o3 = int.tryParse(octets[3]);
        if (o0 == null || o1 == null || o2 == null || o3 == null) continue;
        final isPrivate = o0 == 10 || (o0 == 172 && o1 >= 16 && o1 <= 31) || (o0 == 192 && o1 == 168);
        if (!isPrivate) continue;

        for (final delta in const [-1, 1, -2, 2, -3, 3, -4, 4]) {
          final n2 = o2 + delta;
          if (n2 < 0 || n2 > 255) continue;
          final adjSubnet = '$o0.$o1.$n2.';
          if (subnetToLocalIp.containsKey(adjSubnet)) continue;
          exactHostCandidates.add('$adjSubnet$o3');
          if (delta.abs() <= 2 && !adjacentSubnets.contains(adjSubnet)) {
            adjacentSubnets.add(adjSubnet);
          }
        }
      }

      // First probe matching last-octet hosts across adjacent /24s (instant for e.g. .18.115 <-> .17.115)
      if (exactHostCandidates.isNotEmpty) {
        final probePorts = targetPort != 4444 ? [targetPort, 4444] : [4444];
        final List<Future> exactBatch = [];
        for (final candidateIp in exactHostCandidates) {
          final localIpForTarget = pickLocalIpForTarget(candidateIp);
          for (final p in probePorts) {
            exactBatch.add(
              Socket.connect(candidateIp, p, timeout: const Duration(milliseconds: 350)).then((socket) async {
                socket.destroy();
                if (_currentScreen != AppScreen.joinSetup) return;
                if (localIpForTarget.isNotEmpty) _myIp = localIpForTarget;
                final payload = await encryptText(plaintext: "SYNQ_OTP|$localIpForTarget|$otp|$_myDeviceName|$candidateIp|$_myPlatform");
                await sendPing(ip: candidateIp, port: p, payload: payload);
              }).catchError((_) {}),
            );
          }
        }
        await Future.wait(exactBatch);
        int quickWait = 0;
        while (_currentScreen == AppScreen.joinSetup && _joinRejectReason == null && quickWait < 12) {
          await Future.delayed(const Duration(milliseconds: 100));
          quickWait++;
        }
      }

      // If still not connected, scan the nearest adjacent /24 subnets (c±1, c±2)
      for (final adjSubnet in adjacentSubnets) {
        if (!mounted || _currentScreen != AppScreen.joinSetup || _joinRejectReason != null) break;
        final localIpForAdj = pickLocalIpForTarget('${adjSubnet}1');
        for (int i = 1; i <= 254; i += 64) {
          if (!mounted || _currentScreen != AppScreen.joinSetup || _joinRejectReason != null) break;
          final List<Future> batch = [];
          for (int j = i; j < i + 64 && j <= 254; j++) {
            final targetIp = '$adjSubnet$j';
            if (exactHostCandidates.contains(targetIp)) continue;
            batch.add(
              Socket.connect(targetIp, 4444, timeout: const Duration(milliseconds: 250)).then((socket) async {
                socket.destroy();
                if (_currentScreen != AppScreen.joinSetup) return;
                if (localIpForAdj.isNotEmpty) _myIp = localIpForAdj;
                final payload = await encryptText(plaintext: "SYNQ_OTP|$localIpForAdj|$otp|$_myDeviceName|$targetIp|$_myPlatform");
                await sendPing(ip: targetIp, port: 4444, payload: payload);
              }).catchError((_) {}),
            );
          }
          await Future.wait(batch);
          await Future.delayed(const Duration(milliseconds: 10));
        }
      }
    }

    int waitLoops = 0;
    while (_currentScreen == AppScreen.joinSetup && _joinRejectReason == null && waitLoops < 24) {
      await Future.delayed(const Duration(milliseconds: 100));
      waitLoops++;
    }

    if (mounted && _currentScreen == AppScreen.joinSetup) {
      _showMinimalAlert(_joinRejectReason ?? "❌ No session found with that OTP.");
      setState(() => _isJoining = false);
    }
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
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        if (_selectedSenderFilter == msg.senderName) {
                          _selectedSenderFilter = null;
                        } else {
                          _selectedSenderFilter = msg.senderName;
                        }
                      });
                    },
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            msg.senderName,
                            style: TextStyle(
                              fontSize: 11,
                              color: _selectedSenderFilter == msg.senderName ? _myColor : _text2,
                              fontWeight: FontWeight.w800,
                              decoration: _selectedSenderFilter == msg.senderName ? TextDecoration.underline : TextDecoration.none,
                              decorationColor: _myColor,
                            ),
                          ),
                          Text(
                            " • ${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}",
                            style: TextStyle(fontSize: 11, color: _text2, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
                  ),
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
      _showMinimalAlert("⚠️ No active people");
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

  Future<void> _flushTrackpadMotion() async {
    final target = _activeTrackpadPeer;
    if (target == null || _trackpadSending) return;

    final int dx = _trackpadAccumX.round().clamp(-127, 127);
    final int dy = _trackpadAccumY.round().clamp(-127, 127);
    if (dx == 0 && dy == 0) return;

    _trackpadAccumX -= dx;
    _trackpadAccumY -= dy;
    _trackpadSending = true;

    try {
      await trackpadMotion(ip: target.ip, port: 4444, dx: dx, dy: dy);
    } finally {
      _trackpadSending = false;
      if (_isTrackpadMode && (_trackpadAccumX.abs() >= 1.0 || _trackpadAccumY.abs() >= 1.0)) {
        _flushTrackpadMotion();
      }
    }
  }

  Future<void> _flushTrackpadScroll() async {
    final target = _activeTrackpadPeer;
    if (target == null || _trackpadScrollSending) return;

    final int sx = (_scrollAccumX / 3.0).round().clamp(-127, 127);
    final int sy = (_scrollAccumY / 3.0).round().clamp(-127, 127);
    if (sx == 0 && sy == 0) return;

    _scrollAccumX -= sx * 3.0;
    _scrollAccumY -= sy * 3.0;
    _trackpadScrollSending = true;

    try {
      await trackpadClick(ip: target.ip, port: 4444, x: sx, y: sy, button: 10);
    } finally {
      _trackpadScrollSending = false;
    }
  }

  Future<void> _sendTrackpadClick(int x, int y, int button) async {
    final target = _activeTrackpadPeer;
    if (target == null) return;
    await trackpadClick(ip: target.ip, port: 4444, x: x, y: y, button: button);
  }

  Widget _buildTrackpadOverlay() {
    if (!_isTrackpadMode) return const SizedBox.shrink();
    final activeTarget = _activeTrackpadPeer;
    final targetList = _trackpadTargetPeers;

    return Container(
      color: _bg.withValues(alpha: 0.90),
      child: Stack(
        children: [
          Positioned.fill(
            child: _StaticWallpaper(isDark: _isDarkMode, isChat: true),
          ),
          // Full-area touch surface
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (_) {
                _trackpadAccumX = 0.0;
                _trackpadAccumY = 0.0;
                _scrollAccumX = 0.0;
                _scrollAccumY = 0.0;
              },
              onScaleUpdate: (details) {
                final delta = details.focalPointDelta;
                if (details.pointerCount >= 2) {
                  _scrollAccumX += delta.dx;
                  _scrollAccumY += delta.dy;
                  _flushTrackpadScroll();
                } else {
                  final accel = 1.0 + (delta.distance * 0.03).clamp(0.0, 1.5);
                  final gain = _trackpadSensitivity * accel;
                  _trackpadAccumX += delta.dx * gain;
                  _trackpadAccumY += delta.dy * gain;
                  _flushTrackpadMotion();
                }
              },
              onTap: () {
                HapticFeedback.selectionClick();
                if (_trackpadDragLocked) {
                  setState(() => _trackpadDragLocked = false);
                  _sendTrackpadClick(0, 0, 12);
                } else {
                  _sendTrackpadClick(0, 0, 1);
                }
              },
              onDoubleTap: () {
                HapticFeedback.lightImpact();
                _sendTrackpadClick(0, 0, 1);
                Future.delayed(const Duration(milliseconds: 55), () {
                  _sendTrackpadClick(0, 0, 1);
                });
              },
              onLongPress: () {
                HapticFeedback.mediumImpact();
                _sendTrackpadClick(0, 0, 2);
              },
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      (activeTarget?.color ?? _myColor).withValues(alpha: 0.08),
                      (activeTarget?.color ?? _myColor).withValues(alpha: 0.02),
                    ],
                  ),
                  border: Border.all(color: (activeTarget?.color ?? _myColor).withValues(alpha: 0.25), width: 1.0),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.touch_app_rounded,
                        size: 68,
                        color: (activeTarget?.color ?? _myColor).withValues(alpha: 0.28),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        activeTarget == null ? "No Connected PC" : "Controlling ${activeTarget.name}",
                        style: TextStyle(
                          color: activeTarget?.color ?? _myColor,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Text(
                          activeTarget == null
                              ? "Connect to a desktop PC or laptop to control its cursor"
                              : "1-finger drag: move • Tap: click • 2-finger drag: scroll • Long press: right click",
                          style: TextStyle(color: _text2, fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Top bar: Sensitivity + Target PC Selector + Close
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: SafeArea(
              child: Row(
                children: [
                  BouncyCard(
                    onTap: () {
                      setState(() {
                        if (_trackpadSensitivity < 1.5) {
                          _trackpadSensitivity = 1.8;
                        } else if (_trackpadSensitivity < 2.2) {
                          _trackpadSensitivity = 2.6;
                        } else {
                          _trackpadSensitivity = 1.0;
                        }
                      });
                    },
                    child: liquidGlassMorphism(
                      radius: 20,
                      opacity: 0.2,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Text(
                          "${_trackpadSensitivity.toStringAsFixed(1)}x",
                          style: TextStyle(color: _text1, fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Center(
                      child: BouncyCard(
                        onTap: () {
                          if (targetList.isNotEmpty) {
                            _showTrackpadDevicePicker(enableAfterPick: false);
                          }
                        },
                        child: liquidGlassMorphism(
                          radius: 20,
                          opacity: 0.22,
                          glowColor: activeTarget?.color,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.laptop_mac_rounded, size: 15, color: activeTarget?.color ?? _text2),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    activeTarget?.name ?? "No Target",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: _text1, fontSize: 12, fontWeight: FontWeight.w800),
                                  ),
                                ),
                                if (targetList.length > 1) ...[
                                  const SizedBox(width: 4),
                                  Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: _text2),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  BouncyCard(
                    onTap: _toggleTrackpadMode,
                    child: liquidGlassMorphism(
                      radius: 24,
                      opacity: 0.2,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Icon(Icons.close_rounded, color: _text1, size: 22),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom mouse buttons: Left, Drag Lock, Right, Exit
          Positioned(
            bottom: 20,
            left: 16,
            right: 16,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: BouncyCard(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            _sendTrackpadClick(0, 0, 1);
                          },
                          child: liquidGlassMorphism(
                            radius: 18,
                            opacity: 0.18,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Text("Left Click", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 13, fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      BouncyCard(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          setState(() => _trackpadDragLocked = !_trackpadDragLocked);
                          _sendTrackpadClick(0, 0, _trackpadDragLocked ? 11 : 12);
                        },
                        child: liquidGlassMorphism(
                          radius: 18,
                          opacity: _trackpadDragLocked ? 0.35 : 0.18,
                          glowColor: _trackpadDragLocked ? _myColor : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                            child: Text(
                              _trackpadDragLocked ? "Dragging" : "Drag",
                              style: TextStyle(color: _trackpadDragLocked ? _myColor : _text1, fontSize: 13, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: BouncyCard(
                          onTap: () {
                            HapticFeedback.mediumImpact();
                            _sendTrackpadClick(0, 0, 2);
                          },
                          child: liquidGlassMorphism(
                            radius: 18,
                            opacity: 0.18,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Text("Right Click", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 13, fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  BouncyCard(
                    onTap: _toggleTrackpadMode,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                      ),
                      child: const Text(
                        "Exit Trackpad Mode",
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.redAccent, fontSize: 13, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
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
        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 5),
          width: 44,
          height: 54,
          decoration: BoxDecoration(
            color: (hasText || isActive)
                ? userColors[1].withValues(alpha: 0.16)
                : (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: hasText
                  ? userColors[1]
                  : (isActive
                      ? userColors[1].withValues(alpha: 0.65)
                      : (_isDarkMode ? Colors.white : Colors.black).withValues(alpha: 0.12)),
              width: (hasText || isActive) ? 1.6 : 1.0,
            ),
            boxShadow: (hasText || isActive)
                ? [BoxShadow(color: userColors[1].withValues(alpha: 0.16), blurRadius: 12)]
                : [],
          ),
          alignment: Alignment.center,
          child: Text(
            hasText ? _joinPinCtrl.text[index] : "",
            style: TextStyle(color: userColors[1], fontSize: 22, fontWeight: FontWeight.w900),
          ),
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
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: liquidGlassMorphism(
                        radius: 99,
                        opacity: 0.10,
                        glowColor: userColors[0],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: userColors[0],
                                  boxShadow: [BoxShadow(color: userColors[0].withValues(alpha: 0.7), blurRadius: 8)],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                "LOCAL • ENCRYPTED • P2P",
                                style: TextStyle(color: _text2, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.6),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      "SYNQ",
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _text1, fontSize: 48, fontWeight: FontWeight.w900, letterSpacing: 6),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "Instant local workspace across your devices.",
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _text2, fontSize: 14, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 44),
                    Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: isMobile ? double.infinity : 380),
                        child: liquidGlassMorphism(
                          radius: 22,
                          opacity: 0.10,
                          glowColor: _myColor,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                            child: TextField(
                              controller: _nameCtrl,
                              textAlign: TextAlign.center,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => FocusScope.of(context).unfocus(),
                              style: TextStyle(color: _text1, fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: "Device Name",
                                hintStyle: TextStyle(color: _text2.withValues(alpha: 0.45)),
                              ),
                              onChanged: (v) async {
                                _myDeviceName = v;
                                final p = await SharedPreferences.getInstance();
                                p.setString('custom_device_name', v);
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 36),
                    if (isMobile)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ParallaxActionCard(
                            title: "Host Session",
                            subtitle: "Create room & share OTP/QR",
                            icon: Icons.wifi_tethering_rounded,
                            color: userColors[0],
                            isMobile: true,
                            panelColor: _panel,
                            textColor: _text1,
                            isDark: _isDarkMode,
                            onTap: () => setState(() {
                              _isHost = true;
                              _myColor = userColors[0];
                              _currentScreen = AppScreen.hostSetup;
                            }),
                          ),
                          const SizedBox(height: 16),
                          ParallaxActionCard(
                            title: "Join Session",
                            subtitle: "Enter 6-digit OTP or scan QR",
                            icon: Icons.login_rounded,
                            color: userColors[1],
                            isMobile: true,
                            panelColor: _panel,
                            textColor: _text1,
                            isDark: _isDarkMode,
                            onTap: () => setState(() {
                              _isHost = false;
                              _isJoining = false;
                              _joinPinCtrl.clear();
                              _currentScreen = AppScreen.joinSetup;
                            }),
                          ),
                        ],
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: ParallaxActionCard(
                              title: "Host Session",
                              subtitle: "Create room & share OTP/QR",
                              icon: Icons.wifi_tethering_rounded,
                              color: userColors[0],
                              isMobile: false,
                              panelColor: _panel,
                              textColor: _text1,
                              isDark: _isDarkMode,
                              onTap: () => setState(() {
                                _isHost = true;
                                _myColor = userColors[0];
                                _currentScreen = AppScreen.hostSetup;
                              }),
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            child: ParallaxActionCard(
                              title: "Join Session",
                              subtitle: "Enter 6-digit OTP or scan QR",
                              icon: Icons.login_rounded,
                              color: userColors[1],
                              isMobile: false,
                              panelColor: _panel,
                              textColor: _text1,
                              isDark: _isDarkMode,
                              onTap: () => setState(() {
                                _isHost = false;
                                _isJoining = false;
                                _joinPinCtrl.clear();
                                _currentScreen = AppScreen.joinSetup;
                              }),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHostSetup() {
    return SafeArea(
      key: const ValueKey('host_setup'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 16, top: 14),
            child: Align(
              alignment: Alignment.topLeft,
              child: BouncyCard(
                onTap: () => setState(() => _currentScreen = AppScreen.entry),
                child: liquidGlassMorphism(
                  radius: 18,
                  opacity: 0.12,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Icon(Icons.arrow_back_ios_new_rounded, color: _text1, size: 20),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: liquidGlassMorphism(
                    radius: 30,
                    opacity: 0.10,
                    glowColor: userColors[0],
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text("Name Your Session", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: -0.6)),
                          const SizedBox(height: 8),
                          Text("Give this room a recognizable name.", textAlign: TextAlign.center, style: TextStyle(color: _text2, fontSize: 14)),
                          const SizedBox(height: 28),
                          liquidGlassMorphism(
                            radius: 20,
                            opacity: 0.12,
                            glowColor: userColors[0],
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                              child: TextField(
                                controller: _sessionNameCtrl,
                                style: TextStyle(color: _text1, fontSize: 20, fontWeight: FontWeight.w800),
                                textAlign: TextAlign.center,
                                textInputAction: TextInputAction.go,
                                onEditingComplete: _submitHostAction,
                                onSubmitted: (_) => _submitHostAction(),
                                decoration: InputDecoration(
                                  hintText: "E.g. Project Sync",
                                  hintStyle: TextStyle(color: _text2.withValues(alpha: 0.5)),
                                  border: InputBorder.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              // Max People Liquid-Glass Scroll Wheel (2..10)
                              Expanded(
                                child: liquidGlassMorphism(
                                  radius: 22,
                                  opacity: 0.11,
                                  glowColor: userColors[0],
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(Icons.group_rounded, color: userColors[0], size: 14),
                                            const SizedBox(width: 5),
                                            Text("MAX PEOPLE", style: TextStyle(color: _text2, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.9)),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        SizedBox(
                                          height: 112,
                                          child: Stack(
                                            alignment: Alignment.center,
                                            children: [
                                              // Frosted center selection lens
                                              IgnorePointer(
                                                child: Container(
                                                  height: 36,
                                                  margin: const EdgeInsets.symmetric(horizontal: 6),
                                                  decoration: BoxDecoration(
                                                    borderRadius: BorderRadius.circular(100),
                                                    gradient: LinearGradient(
                                                      colors: [
                                                        userColors[0].withValues(alpha: 0.24),
                                                        const Color(0xFF00C8FF).withValues(alpha: 0.16),
                                                      ],
                                                    ),
                                                    border: Border.all(color: userColors[0].withValues(alpha: 0.5)),
                                                    boxShadow: [
                                                      BoxShadow(color: userColors[0].withValues(alpha: 0.18), blurRadius: 12),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              ListWheelScrollView.useDelegate(
                                                controller: _peopleWheelCtrl,
                                                itemExtent: 36,
                                                perspective: 0.004,
                                                diameterRatio: 1.4,
                                                physics: const FixedExtentScrollPhysics(),
                                                onSelectedItemChanged: (idx) {
                                                  HapticFeedback.selectionClick();
                                                  setState(() => _maxParticipants = idx + 2);
                                                },
                                                childDelegate: ListWheelChildBuilderDelegate(
                                                  childCount: 9, // 2..10
                                                  builder: (context, idx) {
                                                    final value = idx + 2;
                                                    final selected = _maxParticipants == value;
                                                    return Center(
                                                      child: AnimatedScale(
                                                        scale: selected ? 1.12 : 0.86,
                                                        duration: const Duration(milliseconds: 180),
                                                        curve: Curves.easeOutCubic,
                                                        child: AnimatedDefaultTextStyle(
                                                          duration: const Duration(milliseconds: 180),
                                                          style: TextStyle(
                                                            color: selected ? _text1 : _text2.withValues(alpha: 0.45),
                                                            fontSize: selected ? 20 : 15,
                                                            fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
                                                          ),
                                                          child: Text('$value'),
                                                        ),
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              // Session Time Limit Liquid-Glass Scroll Wheel
                              Expanded(
                                child: liquidGlassMorphism(
                                  radius: 22,
                                  opacity: 0.11,
                                  glowColor: const Color(0xFF00C8FF),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            const Icon(Icons.timer_outlined, color: Color(0xFF00C8FF), size: 14),
                                            const SizedBox(width: 5),
                                            Text("TIME LIMIT", style: TextStyle(color: _text2, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.9)),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        SizedBox(
                                          height: 112,
                                          child: Stack(
                                            alignment: Alignment.center,
                                            children: [
                                              // Frosted center selection lens
                                              IgnorePointer(
                                                child: Container(
                                                  height: 36,
                                                  margin: const EdgeInsets.symmetric(horizontal: 6),
                                                  decoration: BoxDecoration(
                                                    borderRadius: BorderRadius.circular(100),
                                                    gradient: LinearGradient(
                                                      colors: [
                                                        const Color(0xFF00C8FF).withValues(alpha: 0.24),
                                                        userColors[0].withValues(alpha: 0.16),
                                                      ],
                                                    ),
                                                    border: Border.all(color: const Color(0xFF00C8FF).withValues(alpha: 0.5)),
                                                    boxShadow: [
                                                      BoxShadow(color: const Color(0xFF00C8FF).withValues(alpha: 0.18), blurRadius: 12),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              ListWheelScrollView.useDelegate(
                                                controller: _timeWheelCtrl,
                                                itemExtent: 36,
                                                perspective: 0.004,
                                                diameterRatio: 1.4,
                                                physics: const FixedExtentScrollPhysics(),
                                                onSelectedItemChanged: (idx) {
                                                  HapticFeedback.selectionClick();
                                                  setState(() => _selectedSessionMinutes = _sessionTimeOptions[idx]);
                                                },
                                                childDelegate: ListWheelChildBuilderDelegate(
                                                  childCount: _sessionTimeOptions.length,
                                                  builder: (context, idx) {
                                                    final mins = _sessionTimeOptions[idx];
                                                    final selected = _selectedSessionMinutes == mins;
                                                    return Center(
                                                      child: AnimatedScale(
                                                        scale: selected ? 1.12 : 0.86,
                                                        duration: const Duration(milliseconds: 180),
                                                        curve: Curves.easeOutCubic,
                                                        child: AnimatedDefaultTextStyle(
                                                          duration: const Duration(milliseconds: 180),
                                                          style: TextStyle(
                                                            color: selected ? _text1 : _text2.withValues(alpha: 0.45),
                                                            fontSize: selected ? 18 : 14,
                                                            fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
                                                          ),
                                                          child: Text(_formatSessionMinutes(mins)),
                                                        ),
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 22),
                          BouncyCard(
                            onTap: _submitHostAction,
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 18),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [userColors[0], userColors[0].withValues(alpha: 0.75)],
                                ),
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: [BoxShadow(color: userColors[0].withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 6))],
                              ),
                              child: const Text("Generate OTP & Start", textAlign: TextAlign.center, style: TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w900)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJoinSetup() {
    return SafeArea(
      key: const ValueKey('join_setup'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 16, top: 14),
            child: Align(
              alignment: Alignment.topLeft,
              child: BouncyCard(
                onTap: () => setState(() {
                  _isJoining = false;
                  _currentScreen = AppScreen.entry;
                }),
                child: liquidGlassMorphism(
                  radius: 18,
                  opacity: 0.12,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Icon(Icons.arrow_back_ios_new_rounded, color: _text1, size: 20),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: liquidGlassMorphism(
                    radius: 30,
                    opacity: 0.10,
                    glowColor: userColors[1],
                    child: Padding(
                      padding: const EdgeInsets.all(26),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text("Join Session", textAlign: TextAlign.center, style: TextStyle(color: _text1, fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: -0.6)),
                          const SizedBox(height: 8),
                          Text("Enter the 6-digit OTP provided by the Host.", textAlign: TextAlign.center, style: TextStyle(color: _text2, fontSize: 14)),
                          const SizedBox(height: 32),
                          GestureDetector(
                            onTap: () => FocusScope.of(context).requestFocus(_otpFocusNode),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Opacity(
                                  opacity: 0,
                                  child: TextField(
                                    controller: _joinPinCtrl,
                                    keyboardType: TextInputType.number,
                                    maxLength: 6,
                                    focusNode: _otpFocusNode,
                                    autofocus: true,
                                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                    onSubmitted: (_) => _submitJoinAction(),
                                    onChanged: (v) { setState((){}); if (v.length == 6) _submitJoinAction(); },
                                    decoration: const InputDecoration(counterText: ""),
                                  ),
                                ),
                                _buildOtpBoxes(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 32),
                          RadarButton(
                            isScanning: _isJoining,
                            onTap: _submitJoinAction,
                            color: userColors[1],
                            text: "Find & Join",
                            textColor: Colors.black,
                          ),
                          if (Platform.isAndroid || Platform.isIOS) ...[
                            const SizedBox(height: 16),
                            RadarButton(
                              isScanning: false,
                              onTap: _scanQrCodeToJoin,
                              color: userColors[0],
                              text: "Scan QR Code",
                              textColor: Colors.black,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatScreen() {
    List<SynqMsg> filtered = _messages.where((m) {
      final matchesType = _currentFilter == null || m.type == _currentFilter;
      final matchesSender = _selectedSenderFilter == null || m.senderName == _selectedSenderFilter;
      return matchesType && matchesSender;
    }).toList();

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
            Positioned.fill(child: _StaticWallpaper(isDark: _isDarkMode, isChat: true)),

            if (filtered.isEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: liquidGlassMorphism(
                    radius: 28,
                    opacity: 0.08,
                    glowColor: _myColor,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.auto_awesome_rounded, color: _myColor.withValues(alpha: 0.8), size: 36),
                          const SizedBox(height: 12),
                          Text(
                            _currentFilter == null ? "Session Ready" : "No ${_sortLabel(_currentFilter)} items yet",
                            style: TextStyle(color: _text1, fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _peers.isEmpty
                                ? "Share the OTP or QR code from the key button to connect devices."
                                : "Send text, paste code, or drop files to share with ${_peers.length} connected device(s).",
                            textAlign: TextAlign.center,
                            style: TextStyle(color: _text2, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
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
                  padding: const EdgeInsets.only(top: 100, bottom: 180),
                  itemCount: filtered.length,
                  itemBuilder: (c, i) => _buildChatBubble(filtered[filtered.length - 1 - i]),
                ),
              ),

            if (_selectedSenderFilter != null)
              Positioned(
                top: _isTransferring ? 156 : 86,
                left: 20,
                right: 20,
                child: Center(
                  child: liquidGlassMorphism(
                    radius: 100,
                    opacity: 0.16,
                    glowColor: _myColor,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16, right: 8, top: 6, bottom: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.filter_alt_rounded, color: _myColor, size: 16),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              "$_selectedSenderFilter (${filtered.length})",
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: _text1, fontSize: 12, fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(width: 6),
                          BouncyCard(
                            onTap: () => setState(() => _selectedSenderFilter = null),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: _myColor.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(100),
                                border: Border.all(color: _myColor.withValues(alpha: 0.45)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.close_rounded, color: _text1, size: 14),
                                  const SizedBox(width: 3),
                                  Text("Close", style: TextStyle(color: _text1, fontSize: 11, fontWeight: FontWeight.w800)),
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

            if (_isTransferring)
              Positioned(
                top: 90,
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

            // Unified Top Bar: Left (clickable device name + connected count, NO OTP), Middle (session time), Right (actions + Oreo/Hotdog menu)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final bool isWide = constraints.maxWidth >= 560;
                    final double itemW = isWide ? 42.0 : 34.0;
                    final List<IconData> rightIcons = [
                      Icons.key_rounded,
                      if (Platform.isAndroid) Icons.touch_app_rounded,
                      Icons.menu_rounded,
                      Icons.power_settings_new_rounded,
                    ];
                    final List<Widget Function(Color color)?> rightCustomBuilders = [
                      null,
                      if (Platform.isAndroid) null,
                      (c) => _OreoHotDogMenuIcon(color: c, size: 19),
                      null,
                    ];
                    final List<Color> rightColors = [
                      userColors[0],
                      if (Platform.isAndroid) userColors[4],
                      userColors[1],
                      Colors.redAccent,
                    ];
                    final List<VoidCallback> rightActions = [
                      _showOtpBubble,
                      if (Platform.isAndroid) _toggleTrackpadMode,
                      _showOreoMenu,
                      _showExitConfirmation,
                    ];

                    final leftWidget = Align(
                      alignment: Alignment.centerLeft,
                      child: BouncyCard(
                        onTap: () => _showUsersBubble(alignLeft: true),
                        child: liquidGlassMorphism(
                          radius: 18,
                          opacity: 0.14,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _myDeviceName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: _text1, fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: -0.3),
                                      ),
                                      if (_sessionName.isNotEmpty)
                                        Text(
                                          _sessionName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: _text2, fontSize: 10, fontWeight: FontWeight.w600),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: _myColor.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: _myColor.withValues(alpha: 0.4)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.devices_rounded, size: 11, color: _myColor),
                                      const SizedBox(width: 3),
                                      Text(
                                        "${_peers.length + 1}/5",
                                        style: TextStyle(color: _myColor, fontSize: 11, fontWeight: FontWeight.w900),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );

                    final timerWidget = liquidGlassMorphism(
                      radius: 14,
                      opacity: 0.12,
                      glowColor: const Color(0xFFFF3366),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Text(
                          "${_sessionSecondsRemaining ~/ 60}:${(_sessionSecondsRemaining % 60).toString().padLeft(2, '0')}",
                          style: const TextStyle(color: Color(0xFFFF3366), fontWeight: FontWeight.w900, fontSize: 13),
                        ),
                      ),
                    );

                    final rightBar = Align(
                      alignment: Alignment.centerRight,
                      child: MagnifyingScrubBar(
                        isDark: _isDarkMode,
                        icons: rightIcons,
                        customBuilders: rightCustomBuilders,
                        specificColors: rightColors,
                        selectedIndex: -1,
                        itemWidth: itemW,
                        height: 36,
                        accentColor: Colors.white,
                        onSelect: (idx) {
                          if (idx >= 0 && idx < rightActions.length) {
                            rightActions[idx]();
                          }
                        },
                      ),
                    );

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: leftWidget),
                          const SizedBox(width: 8),
                          timerWidget,
                          const SizedBox(width: 8),
                          if (isWide) Expanded(child: rightBar) else rightBar,
                        ],
                      ),
                    );
                  },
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
                        Text("Drop to send to ${_peers.length} people", style: TextStyle(color: _myColor, fontSize: 24, fontWeight: FontWeight.w900)),
                      ],
                    ),
                  ),
                ),
              ),

            // Trackpad overlay
            _buildTrackpadOverlay(),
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
                child: _StaticWallpaper(
                  isDark: _isDarkMode,
                  isChat: false,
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
  final void Function(String otp, String? ip, int port) onScan;
  const _QrScannerScreen({required this.onScan});

  @override
  State<_QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<_QrScannerScreen> with WidgetsBindingObserver {
  final MobileScannerController controller = MobileScannerController(
    facing: CameraFacing.back,
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _scanned = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_scanned) {
          controller.start();
        }
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        controller.stop();
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text("Scan QR Code", style: TextStyle(color: Colors.white)),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on, color: Colors.white),
            onPressed: () => controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: controller,
            errorBuilder: (context, error, child) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.videocam_off, color: Colors.white70, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        "Camera unavailable (${error.errorCode.name})",
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        error.errorDetails?.message ?? "Check camera permission or close other camera apps.",
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        children: [
                          ElevatedButton(
                            onPressed: () => controller.start(),
                            child: const Text("Retry"),
                          ),
                          OutlinedButton(
                            onPressed: () => openAppSettings(),
                            style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                            child: const Text("Open Settings"),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
            onDetect: (capture) {
              if (_scanned) return;
              final List<Barcode> barcodes = capture.barcodes;
              for (final barcode in barcodes) {
                final raw = barcode.rawValue?.trim();
                if (raw == null || !raw.startsWith('synq://join')) continue;
                final uri = Uri.tryParse(raw);
                if (uri == null) continue;
                final otp = uri.queryParameters['otp']?.trim();
                if (otp != null && RegExp(r'^\d{6}$').hasMatch(otp)) {
                  setState(() => _scanned = true);
                  final ip = uri.queryParameters['ip']?.trim();
                  final port = int.tryParse(uri.queryParameters['port'] ?? '') ?? 4444;
                  controller.stop();
                  widget.onScan(otp, ip, port);
                  return;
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

