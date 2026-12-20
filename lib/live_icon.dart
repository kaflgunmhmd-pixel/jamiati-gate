import 'package:flutter/material.dart';

/// أيقونة تنبض بحركة هادئة
class LiveIcon extends StatefulWidget {
  final IconData icon;
  final double size;
  final Color? color;
  const LiveIcon(this.icon, {super.key, this.size = 28, this.color});

  @override
  State<LiveIcon> createState() => _LiveIconState();
}

class _LiveIconState extends State<LiveIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: Tween(begin: 0.88, end: 1.12)
          .animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
      child: Icon(widget.icon, size: widget.size, color: widget.color),
    );
  }
}
