import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api.dart';
import '../theme.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List items = [];
  @override
  void initState() {
    super.initState();
    Api.get('/notifications').then((r) { if (mounted) setState(() => items = r); Api.post('/notifications/read-all'); }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Notifications')),
        body: items.isEmpty
            ? const Center(child: Text('No notifications', style: TextStyle(color: C.muted)))
            : ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final n = items[i];
                  return Container(
                    color: n['read'] == true ? Colors.white : const Color(0xFFF6FBF8),
                    child: ListTile(
                      title: Text(n['title'], style: TextStyle(fontWeight: n['read'] == true ? FontWeight.w500 : FontWeight.w700)),
                      subtitle: Text('${n['body']}\n${DateFormat('d MMM, hh:mm a').format(DateTime.parse(n['createdAt']).toLocal())}'),
                      isThreeLine: true,
                    ),
                  );
                },
              ),
      );
}
