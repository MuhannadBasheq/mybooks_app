import 'dart:math';
import 'package:flutter/material.dart';
import 'dart:ui';

class SplashScreen extends StatefulWidget {
  final Duration duration;
  final Widget nextScreen;
  const SplashScreen({Key? key, required this.nextScreen, this.duration = const Duration(milliseconds: 1600)}) : super(key: key);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _openAnim; // 0..1 book open
  late final Animation<double> _scaleAnim; // scale pop
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);

    _openAnim = CurvedAnimation(parent: _ctrl, curve: const Interval(0.0, 0.75, curve: Curves.easeInOut));
    _scaleAnim = Tween<double>(begin: 0.85, end: 1.0).animate(CurvedAnimation(parent: _ctrl, curve: const Interval(0.6, 1.0, curve: Curves.elasticOut)));
    _fadeAnim = CurvedAnimation(parent: _ctrl, curve: const Interval(0.7, 1.0, curve: Curves.easeIn));

    _ctrl.forward();

    // بعد انتهاء الأنميشن، ننتقل للصفحة التالية
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        Future.microtask(() {
          Navigator.of(context).pushReplacement(
            PageRouteBuilder(pageBuilder: (_, __, ___) => widget.nextScreen, transitionDuration: const Duration(milliseconds: 500), transitionsBuilder: (_, a, __, c) {
              return FadeTransition(opacity: a, child: c);
            }),
          );
        });
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  // يساعدنا على عمل دوران ثلاثي الأبعاد حول المحور Y
  Matrix4 _rotationY(double t) {
    final m = Matrix4.identity();
    m.setEntry(3, 2, 0.001); // perspective
    m.rotateY(t);
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final coverColor = theme.colorScheme.primary;
    final pageColor = theme.colorScheme.surface;

    return Scaffold(
      backgroundColor: theme.colorScheme.background,
      body: Center(
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, child) {
            // open progress 0..1 mapped to angles
            final progress = _openAnim.value;
            final leftAngle = lerpDouble(pi / 2, 0.0, progress)!;  // left page rotates from 90deg to 0
            final rightAngle = lerpDouble(0.0, -pi / 2, progress)!; // right page rotates from 0 to -90deg (you can invert for other effect)

            return Transform.scale(
              scale: _scaleAnim.value,
              child: Opacity(
                opacity: _fadeAnim.value,
                child: SizedBox(
                  width: 180,
                  height: 220,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // back cover (a bit larger)
                      Positioned.fill(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                          decoration: BoxDecoration(
                            color: coverColor,
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 18, offset: Offset(0, 8))],
                          ),
                        ),
                      ),

                      // left page (rotating outward)
                      Positioned(
                        left: 12,
                        top: 18,
                        bottom: 18,
                        width: 78,
                        child: Transform(
                          transform: _rotationY(leftAngle),
                          alignment: Alignment.centerLeft,
                          child: Container(
                            decoration: BoxDecoration(
                              color: pageColor,
                              borderRadius: BorderRadius.horizontal(left: Radius.circular(6)),
                              boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(2, 3))],
                            ),
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(height: 10, width: 50, color: Colors.grey[300]),
                                const SizedBox(height: 8),
                                Container(height: 8, width: 36, color: Colors.grey[300]),
                                const Spacer(),
                                Container(height: 8, width: 60, color: Colors.grey[300]),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // right page (rotating inward)
                      Positioned(
                        right: 12,
                        top: 18,
                        bottom: 18,
                        width: 78,
                        child: Transform(
                          transform: _rotationY(rightAngle),
                          alignment: Alignment.centerRight,
                          child: Container(
                            decoration: BoxDecoration(
                              color: pageColor,
                              borderRadius: BorderRadius.horizontal(right: Radius.circular(6)),
                              boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(-2, 3))],
                            ),
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Container(height: 10, width: 50, color: Colors.grey[300]),
                                const SizedBox(height: 8),
                                Container(height: 8, width: 36, color: Colors.grey[300]),
                                const Spacer(),
                                Container(height: 8, width: 60, color: Colors.grey[300]),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // small bookmark/icon on cover center
                      Positioned(
                        top: 6,
                        child: Icon(Icons.menu_book_rounded, size: 34, color: theme.colorScheme.onPrimary),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
