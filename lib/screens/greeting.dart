import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api.dart';
import '../theme.dart';

String eventIcon(dynamic kind) => switch (kind) { 'EVENT' => '📅', 'ANNOUNCEMENT' => '📢', 'HOLIDAY' => '🎊', _ => '🎉' };

/// Emoji and animation for a day: what the admin chose, otherwise from the holiday's name.
({String emoji, String effect}) lookOf(Map e) {
  final name = '${e['title'] ?? ''}'.toLowerCase();
  (String, String) guess() {
    if (e['kind'] == 'BIRTHDAY') return ('🎂', 'FLOWERS');
    if (name.contains('christmas')) return ('🎄', 'SNOW');
    if (name.contains('diwali') || name.contains('deepavali')) return ('🪔', 'FIREWORKS');
    if (name.contains('new year')) return ('🎆', 'FIREWORKS');
    if (name.contains('holi')) return ('🎨', 'CONFETTI');
    if (name.contains('sankranti') || name.contains('pongal')) return ('🪁', 'CONFETTI');
    if (name.contains('independence') || name.contains('republic') || name.contains('gandhi')) return ('🇮🇳', 'CONFETTI');
    if (name.contains('eid') || name.contains('ramzan') || name.contains('ramadan')) return ('🌙', 'CONFETTI');
    if (name.contains('ganesh')) return ('🙏', 'FLOWERS');
    if (name.contains('valentine')) return ('❤️', 'HEARTS');
    if (e['kind'] == 'ANNOUNCEMENT') return ('📢', 'NONE');
    if (e['kind'] == 'EVENT') return ('📅', 'CONFETTI');
    return (e['kind'] == 'HOLIDAY' ? '🎊' : '🎉', 'CONFETTI');
  }
  final g = guess(), emoji = '${e['emoji'] ?? ''}'.trim(), effect = '${e['effect'] ?? ''}';
  return (emoji: emoji.isNotEmpty ? emoji : g.$1, effect: effect.isNotEmpty ? effect : g.$2);
}

/// The greeting of the day: a holiday, the employee's birthday, or events the admin marked with "greeting pop-up".
/// It opens with the app until the employee closes it with ×, at most [maxShows] times a day. After that a small
/// bubble stays on the screen for the rest of the day; it can be dragged anywhere and opens the card again.
class Greeting {
  static const maxShows = 4;
  /// Today's greetings; the bubble shows them once the card was closed.
  static final ValueNotifier<List<Map>> today = ValueNotifier(const []);
  static final ValueNotifier<bool> bubble = ValueNotifier(false);
  static bool _open = false;

  static List<Map> itemsOf(Map f) => [
        if (f['birthday'] != null) {'kind': 'BIRTHDAY', 'title': 'Happy birthday, ${f['birthday']['name']}!', 'note': 'Wishing you a wonderful year ahead from all of us. 💐'},
        if (f['holiday'] != null) {'kind': 'HOLIDAY', 'title': f['holiday']['name'], 'note': 'Happy holiday! The office is closed today.', 'emoji': f['holiday']['emoji'], 'effect': f['holiday']['effect']},
        for (final e in (f['events'] as List? ?? const [])) if (e['popup'] == true) e as Map,
      ];

  static Future<void> maybeShow(BuildContext context) async {
    try {
      final f = await Api.get('/events/feed');
      final items = itemsOf(f);
      today.value = items;
      if (items.isEmpty || !context.mounted) return;
      final prefs = await SharedPreferences.getInstance();
      final day = '${f['date']}', closed = prefs.getBool('greeting_closed_$day') == true, shown = prefs.getInt('greeting_shown_$day') ?? 0;
      if (closed || shown >= maxShows) { bubble.value = true; return; }
      await prefs.setInt('greeting_shown_$day', shown + 1);
      if (!context.mounted) return;
      final byX = await open(context, items);
      if (byX) await prefs.setBool('greeting_closed_$day', true);
      if (byX || shown + 1 >= maxShows) bubble.value = true;
    } catch (_) {}
  }

  /// Shows the card. True when it was closed with × (not by going back or tapping outside).
  static Future<bool> open(BuildContext context, List<Map> items) async {
    if (_open) return false;
    _open = true;
    bubble.value = false;
    try {
      final r = await showGeneralDialog<bool>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: Colors.black54,
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, __, ___) => GreetingCard(items),
        transitionBuilder: (_, a, __, child) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.elasticOut, reverseCurve: Curves.easeIn), child: FadeTransition(opacity: a, child: child)),
      );
      return r == true;
    } finally {
      _open = false;
    }
  }
}

class GreetingCard extends StatefulWidget {
  final List<Map> items;
  const GreetingCard(this.items, {super.key});
  @override
  State<GreetingCard> createState() => _GreetingCardState();
}

class _GreetingCardState extends State<GreetingCard> with TickerProviderStateMixin {
  late final AnimationController loop = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  late final AnimationController blast = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..forward();
  late final look = lookOf(widget.items.first);
  late final field = Effects(look.effect, Random(7));

  @override
  void dispose() {
    loop.dispose();
    blast.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final birthday = widget.items.first['kind'] == 'BIRTHDAY';
    return Stack(children: [
      Positioned.fill(child: IgnorePointer(child: AnimatedBuilder(animation: Listenable.merge([loop, blast]), builder: (_, __) => CustomPaint(painter: _EffectPainter(field, loop.value, blast.value))))),
      Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            margin: const EdgeInsets.all(28),
            padding: const EdgeInsets.fromLTRB(22, 14, 14, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [birthday ? const Color(0xFFFFEEF3) : look.effect == 'SNOW' ? const Color(0xFFEAF4FF) : const Color(0xFFFFF6E5), Colors.white], begin: Alignment.topCenter, end: Alignment.bottomCenter),
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 24)],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Align(alignment: Alignment.topRight, child: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context, true))),
              AnimatedBuilder(
                animation: loop,
                builder: (_, child) => Transform.rotate(angle: .08 * sin(loop.value * 2 * pi * 3), child: Transform.scale(scale: 1 + .1 * sin(loop.value * 2 * pi * 4).abs(), child: child)),
                child: Text(look.emoji, style: const TextStyle(fontSize: 72)),
              ),
              const SizedBox(height: 8),
              Text(DateFormat('EEEE, d MMMM').format(DateTime.now()), style: const TextStyle(color: C.muted, fontSize: 13)),
              const SizedBox(height: 10),
              for (final e in widget.items) Padding(
                padding: const EdgeInsets.only(bottom: 10, right: 8),
                child: Column(children: [
                  if (e != widget.items.first) Text(lookOf(e).emoji, style: const TextStyle(fontSize: 28)),
                  Text(e['title'] ?? '', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: C.dark)),
                  if ((e['note'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(e['note'], textAlign: TextAlign.center, style: const TextStyle(fontSize: 14))),
                ]),
              ),
              const SizedBox(height: 6),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(birthday ? 'Thank you! 🎉' : 'Thank you!')),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// A small round bubble for the rest of the day, after the card was closed. Drag it anywhere; tap to open the card.
class GreetingBubble extends StatefulWidget {
  const GreetingBubble({super.key});
  @override
  State<GreetingBubble> createState() => _GreetingBubbleState();
}

class _GreetingBubbleState extends State<GreetingBubble> with SingleTickerProviderStateMixin {
  Offset? at;
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: Greeting.bubble,
        builder: (context, on, _) {
          final items = Greeting.today.value;
          if (!on || items.isEmpty) return const SizedBox.shrink();
          final size = MediaQuery.of(context).size, pos = at ?? Offset(size.width - 76, size.height * .18);
          return Positioned(
            left: pos.dx.clamp(4, size.width - 64),
            top: pos.dy.clamp(40, size.height - 140),
            child: GestureDetector(
              onPanUpdate: (d) => setState(() => at = pos + d.delta),
              onTap: () async { await Greeting.open(context, items); Greeting.bubble.value = true; },
              child: AnimatedBuilder(
                animation: c,
                builder: (_, child) => Transform.translate(offset: Offset(0, -4 * c.value), child: child),
                child: Semantics(
                  button: true,
                  label: 'Open today\'s greeting',
                  child: Container(
                    width: 58, height: 58,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: C.primary.withOpacity(.4), width: 2), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 3))]),
                    child: Text(lookOf(items.first).emoji, style: const TextStyle(fontSize: 28)),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

/// The particles of an animation: a burst from the middle at the start (like a party popper), then the effect itself.
class Effects {
  final String kind;
  final List<_P> burst, flow;
  Effects(this.kind, Random r)
      : burst = kind == 'NONE' ? const [] : List.generate(90, (_) => _P(r, kind)),
        flow = kind == 'NONE' ? const [] : List.generate(kind == 'FIREWORKS' ? 0 : 36, (_) => _P(r, kind));
}

class _P {
  final double x, speed, size, sway, phase, angle, power;
  final Color color;
  final String? glyph;
  _P(Random r, String kind)
      : x = r.nextDouble(),
        speed = .5 + r.nextDouble(),
        size = 6 + r.nextDouble() * 8,
        sway = 10 + r.nextDouble() * 30,
        phase = r.nextDouble(),
        angle = r.nextDouble() * 2 * pi,
        power = .35 + r.nextDouble() * .65,
        color = const [Color(0xFFE6A23C), Color(0xFF16845B), Color(0xFFDC5555), Color(0xFF3B5FA8), Color(0xFF6A4BAA), Color(0xFFF2C94C), Color(0xFFEC6FA0)][r.nextInt(7)],
        glyph = switch (kind) {
          'FLOWERS' => const ['🌸', '🌼', '🌺', '💐', '🌷'][r.nextInt(5)],
          'SNOW' => const ['❄️', '❄️', '⭐'][r.nextInt(3)],
          'BALLOONS' => const ['🎈', '🎈', '🎉'][r.nextInt(3)],
          'HEARTS' => const ['❤️', '💖', '💕'][r.nextInt(3)],
          _ => null,
        };
}

class _EffectPainter extends CustomPainter {
  final Effects e;
  final double t, b; // t: endless loop 0..1, b: the burst at the start 0..1
  _EffectPainter(this.e, this.t, this.b);
  final _text = <String, TextPainter>{};

  void _glyph(Canvas c, String g, Offset at, double size) {
    final tp = _text.putIfAbsent('$g$size', () => TextPainter(text: TextSpan(text: g, style: TextStyle(fontSize: size)), textDirection: TextDirection.ltr)..layout());
    tp.paint(c, at - Offset(tp.width / 2, tp.height / 2));
  }

  void _bit(Canvas c, _P p, Offset at, double spin, double opacity, double scale) {
    if (p.glyph != null) return _glyph(c, p.glyph!, at, p.size * 2.2 * scale);
    c.save();
    c.translate(at.dx, at.dy);
    c.rotate(spin);
    c.drawRect(Rect.fromCenter(center: Offset.zero, width: p.size * scale, height: p.size * .55 * scale), Paint()..color = p.color.withOpacity(opacity));
    c.restore();
  }

  @override
  void paint(Canvas canvas, Size s) {
    final mid = Offset(s.width / 2, s.height * .42), reach = s.shortestSide * .75;
    // The burst: everything flies out from the middle, then falls and fades.
    if (b < 1) {
      for (final p in e.burst) {
        final out = Curves.easeOutCubic.transform(b) * reach * p.power;
        final at = mid + Offset(cos(p.angle) * out, sin(p.angle) * out + 260 * b * b);
        _bit(canvas, p, at, (b + p.phase) * 8, (1 - b).clamp(0, 1), 1);
      }
    }
    switch (e.kind) {
      case 'FIREWORKS':
        // Three bursts after each other, in different places.
        for (var k = 0; k < 3; k++) {
          final q = (t * 3 + k / 3) % 1, centre = Offset(s.width * (.2 + .3 * k), s.height * (.18 + .1 * (k % 2)));
          for (var i = 0; i < 28; i++) {
            final a = i / 28 * 2 * pi, d = Curves.easeOut.transform(q) * 90;
            canvas.drawCircle(centre + Offset(cos(a) * d, sin(a) * d + 40 * q * q), 3, Paint()..color = e.burst[(i + k * 7) % e.burst.length].color.withOpacity((1 - q).clamp(0, 1)));
          }
        }
      case 'BALLOONS' || 'HEARTS':
        for (final p in e.flow) {
          final y = s.height + 40 - ((t * p.speed + p.phase) % 1) * (s.height + 80);
          _bit(canvas, p, Offset(p.x * s.width + sin((t + p.phase) * 2 * pi * 2) * p.sway, y), 0, 1, 1);
        }
      case 'NONE':
        break;
      default: // confetti, flowers, snow: falling with a little sway
        final slow = e.kind == 'SNOW' ? .6 : 1.0;
        for (final p in e.flow) {
          final y = ((t * p.speed * slow + p.phase) % 1) * (s.height + 60) - 30;
          _bit(canvas, p, Offset(p.x * s.width + sin((t + p.phase) * 2 * pi * 2) * p.sway, y), (t + p.phase) * 2 * pi * 3, 1, e.kind == 'SNOW' ? .8 : 1);
        }
    }
  }

  @override
  bool shouldRepaint(_EffectPainter o) => true;
}
