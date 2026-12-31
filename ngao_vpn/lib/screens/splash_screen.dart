import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../widgets/beads.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1600), widget.onDone);
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            LiveRings(mode: RingMode.on, size: 290, idle: context.c.line, child: const ShieldMark(width: 90)),
            const SizedBox(height: 28),
            const NgaoWordmark(size: 40),
            const SizedBox(height: 6),
            Text('Internet Bila Mipaka', style: TextStyle(fontSize: 18, color: context.c.soft)),
          ]),
        ),
      );
}

class NgaoWordmark extends StatelessWidget {
  const NgaoWordmark({super.key, this.size = 19});
  final double size;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(text: 'Ngao', children: [TextSpan(text: 'VPN', style: TextStyle(color: context.c.accentText))]),
        style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, letterSpacing: -size * .025),
      );
}
