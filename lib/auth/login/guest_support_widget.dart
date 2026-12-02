import 'dart:async';

import 'package:flutter/material.dart';
import '/backend/backend_calls/backend_calls.dart';

Future<void> showGuestSupport(BuildContext context, String ticket) {
  return showDialog<void>(
    context: context,
    builder: (context) => _GuestSupportDialog(ticket: ticket),
  );
}

class _GuestSupportDialog extends StatefulWidget {
  const _GuestSupportDialog({required this.ticket});

  final String ticket;

  @override
  State<_GuestSupportDialog> createState() => _GuestSupportDialogState();
}

class _GuestSupportDialogState extends State<_GuestSupportDialog> {
  final _controller = TextEditingController();
  List<dynamic> _messages = [];
  Timer? _poller;
  bool _busy = false;
  bool _opened = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_request('openGuestLoginSupport'));
    _poller = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_opened) unawaited(_request('listGuestLoginSupport'));
    });
  }

  Future<void> _request(String endpoint, {String? text}) async {
    if (_busy) return;
    _busy = true;
    try {
      final result = await makeCloudCall(endpoint, {
        'ticket': widget.ticket,
        if (text != null) 'text': text,
      });
      if (!mounted) return;
      setState(() {
        _error = result['success'] == true
            ? null
            : (result['error'] ?? 'Чат временно недоступен').toString();
        if (_error == null) {
          _opened = true;
          _messages = result['messages'] as List? ?? [];
          if (text != null && _controller.text.trim() == text) {
            _controller.clear();
          }
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Чат временно недоступен');
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _poller?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Чат с поддержкой'),
      content: SizedBox(
        width: 420,
        height: 300,
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                reverse: true,
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final message =
                      _messages[_messages.length - index - 1] as Map;
                  return ListTile(
                    dense: true,
                    title: Text((message['text'] ?? '').toString()),
                    subtitle: Text(
                      message['fromSupport'] == true ? 'Поддержка' : 'Вы',
                    ),
                  );
                },
              ),
            ),
            if (_error != null) Text(_error!),
            if (!_opened && _error != null)
              TextButton(
                onPressed: () => _request('openGuestLoginSupport'),
                child: const Text('Повторить подключение'),
              ),
            TextField(
              controller: _controller,
              enabled: _opened,
              maxLength: 1000,
              decoration: const InputDecoration(labelText: 'Сообщение'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
        FilledButton(
          onPressed: !_opened
              ? null
              : () {
                  final text = _controller.text.trim();
                  if (text.isNotEmpty) {
                    unawaited(_request('sendGuestLoginSupport', text: text));
                  }
                },
          child: const Text('Отправить'),
        ),
      ],
    );
  }
}
