import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/bluetooth_service.dart';
import 'services/match_controller.dart';
import 'theme/app_theme.dart';
import 'ui/screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.bgDeep,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const BtDuelApp());
}

class BtDuelApp extends StatefulWidget {
  const BtDuelApp({super.key, this.transport});

  /// Optional injected transport for tests.
  final P2pTransport? transport;

  @override
  State<BtDuelApp> createState() => _BtDuelAppState();
}

class _BtDuelAppState extends State<BtDuelApp> {
  late final P2pTransport _transport;
  late final MatchController _controller;

  @override
  void initState() {
    super.initState();
    _transport = widget.transport ?? NativeBleP2pService();
    _controller = MatchController(ble: _transport);
  }

  @override
  void dispose() {
    _controller.dispose();
    if (widget.transport == null) {
      _transport.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مبارزة البلوتوث',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildDarkTheme(),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: HomeScreen(controller: _controller),
    );
  }
}
