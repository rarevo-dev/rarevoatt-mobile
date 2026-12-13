import 'package:flutter/material.dart';
import '../theme.dart';

class Box extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const Box({super.key, required this.child, this.padding = const EdgeInsets.all(14)});
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: padding, child: child));
}

class StatusBadge extends StatelessWidget {
  final String? status;
  final String? label;
  const StatusBadge(this.status, {super.key, this.label});
  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withOpacity(.1), borderRadius: BorderRadius.circular(4)),
      child: Text(label ?? statusLabel(status), style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class KV extends StatelessWidget {
  final String k, v;
  const KV(this.k, this.v, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [Expanded(child: Text(k, style: const TextStyle(color: C.muted, fontSize: 13))), Text(v, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))]),
      );
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
        child: Row(children: [Expanded(child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15))), if (trailing != null) trailing!]),
      );
}

void toast(BuildContext context, String msg, {bool error = false}) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      behavior: SnackBarBehavior.floating,
      backgroundColor: error ? C.danger : C.text,
      shape: const RoundedRectangleBorder(borderRadius: r6),
    ));

String fmtMin(num? m) => (m == null || m == 0) ? '–' : '${m ~/ 60}h ${(m % 60).round()}m';
