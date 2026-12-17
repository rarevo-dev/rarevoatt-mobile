import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api.dart';
import '../theme.dart';

String eventIcon(dynamic kind) => switch (kind) { 'EVENT' => '📅', 'ANNOUNCEMENT' => '📢', 'HOLIDAY' => '🎊', _ => '🎉' };

/// Once a day: a holiday or a celebration the admin marked with "greeting pop-up" shows an animated card.
class Greeting {
  static Future<void> maybeShow(BuildContext context) async {
    try {
      final f = await Api.get('/events/feed');
      final items = <Map>[
        if (f['holiday'] != null) {'kind': 'HOLIDAY', 'title': f['holiday']['name'], 'note': 'Happy holiday! The office is closed today.'},
        for (final e in (f['events'] as List? ?? const [])) if (e['popup'] == true) e as Map,
      ];
      if (items.isEmpty || !context.mounted) return;
      final prefs = await SharedPreferences.getInstance();
      final key = 'greeting_${f['date']}';
      if (prefs.getBool(key) == true || !context.mounted) return;
      await prefs.setBool(key, true);
      await showGeneralDialog(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: Colors.black54,
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, __, ___) => _GreetingCard(items),
        transitionBuilder: (_, a, __, child) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.elasticOut, reverseCurve: Curves.easeIn), child: FadeTransition(opacity: a, child: child)),
      );
    } catch (_) {}
  }
}

class _GreetingCard extends StatefulWidget {
  final List<Map> items;
  const _GreetingCard(this.items);
  @override
  State<_GreetingCard> createState() => _GreetingCardState();
}

class _GreetingCardState extends State<_GreetingCard> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();
  final rnd = Random();
  late final parts = List.generate(70, (_) => _Bit(rnd));

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final first = widget.items.first;
    return Stack(children: [
      Positioned.fill(child: IgnorePointer(child: AnimatedBuilder(animation: c, builder: (_, __) => CustomPaint(painter: _Confetti(parts, c.value))))),
      Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            margin: const EdgeInsets.all(28),
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFFFFF6E5), Colors.white], begin: Alignment.topCenter, end: Alignment.bottomCenter),
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 24)],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedBuilder(animation: c, builder: (_, child) => Transform.scale(scale: 1 + .08 * sin(c.value * 2 * pi * 2), child: child), child: Text(eventIcon(first['kind']), style: const TextStyle(fontSize: 64))),
              const SizedBox(height: 8),
              Text(DateFormat('EEEE, d MMMM').format(DateTime.now()), style: const TextStyle(color: C.muted, fontSize: 13)),
              const SizedBox(height: 10),
              for (final e in widget.items) Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(children: [
                  Text(e['title'] ?? '', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: C.dark)),
                  if ((e['note'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(e['note'], textAlign: TextAlign.center, style: const TextStyle(fontSize: 14))),
                ]),
              ),
              const SizedBox(height: 6),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Thank you!')),
            ]),
          ),
        ),
      ),
    ]);
  }
}

class _Bit {
  final double x, speed, size, sway, phase;
  final Color color;
  _Bit(Random r)
      : x = r.nextDouble(),
        speed = .5 + r.nextDouble(),
        size = 5 + r.nextDouble() * 6,
        sway = r.nextDouble() * 30,
        phase = r.nextDouble(),
        color = const [Color(0xFFE6A23C), Color(0xFF16845B), Color(0xFFDC5555), Color(0xFF3B5FA8), Color(0xFF6A4BAA), Color(0xFFF2C94C)][r.nextInt(6)];
}

class _Confetti extends CustomPainter {
  final List<_Bit> bits;
  final double t;
  _Confetti(this.bits, this.t);
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint();
    for (final b in bits) {
      final y = ((t * b.speed + b.phase) % 1) * (s.height + 40) - 20;
      final x = b.x * s.width + sin((t + b.phase) * 2 * pi * 2) * b.sway;
      p.color = b.color;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate((t + b.phase) * 2 * pi * 3);
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: b.size, height: b.size * .55), p);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Confetti o) => true;
}
