import 'dart:async';

import 'package:flutter/material.dart';
import '/backend/backend_calls/backend_calls.dart';

class AdminEventAlerts extends StatefulWidget {
  const AdminEventAlerts({super.key});

  @override
  State<AdminEventAlerts> createState() => _AdminEventAlertsState();
}

class _AdminEventAlertsState extends State<AdminEventAlerts> {
  Timer? _timer;
  var _seen = <String>{};
  var _ready = false;
  var _loading = false;
  List<dynamic> _events = [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final response = await makeCloudCall('adminOperationalEvents', {});
      if (!mounted || response['success'] != true) return;
      final events = response['events'] as List? ?? [];
      final newEvents = events.where((event) => !_seen.contains(event['id']));
      if (_ready) {
        for (final event in newEvents.toList().reversed) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text((event['title'] ?? '').toString())),
          );
        }
      }
      _ready = true;
      _seen = events.map((e) => e['id'].toString()).toSet();
      setState(() => _events = events);
    } catch (_) {
      // Keep the last successful results while the API reconnects.
    } finally {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.notifications_active_outlined),
      tooltip: 'Уведомления администратора',
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Уведомления администратора'),
          content: SizedBox(
            width: 420,
            height: 350,
            child: _events.isEmpty
                ? const Center(child: Text('Событий пока нет'))
                : ListView.builder(
                    itemCount: _events.length,
                    itemBuilder: (context, index) {
                      final event = _events[index] as Map;
                      return ListTile(
                        title: Text((event['title'] ?? '').toString()),
                        subtitle: Text((event['body'] ?? '').toString()),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Закрыть'),
            ),
          ],
        ),
      ),
    );
  }
}
