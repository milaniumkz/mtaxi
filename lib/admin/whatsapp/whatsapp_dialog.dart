import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '/backend/backend_calls/backend_calls.dart';

class WhatsAppDialog extends StatefulWidget {
  const WhatsAppDialog({super.key});

  @override
  State<WhatsAppDialog> createState() => _WhatsAppDialogState();
}

class _WhatsAppDialogState extends State<WhatsAppDialog> {
  Timer? _poller;
  Map<String, dynamic> _status = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _poller = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
  }

  Future<void> _refresh({bool connect = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      final result = await makeCloudCall(
        connect ? 'adminWhatsAppConnect' : 'adminWhatsAppStatus',
        {},
      );
      if (mounted) setState(() => _status = result);
    } catch (_) {
      if (mounted) setState(() => _status = {'state': 'unavailable'});
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _poller?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _status['state'];
    final qr = _status['qr'];
    final label = switch (state) {
      'ready' => 'WhatsApp подключён',
      'pairing' =>
        'В WhatsApp Business откройте «Связанные устройства» и отсканируйте QR-код.',
      'connecting' => 'Подключаем WhatsApp…',
      'disabled' => 'На сервере не выбран провайдер WhatsApp.',
      'error' => 'Подключение прервано. Подключите WhatsApp снова.',
      'unavailable' => 'Сервер временно недоступен.',
      'idle' => 'Подключите WhatsApp Business для отправки кодов входа.',
      _ => (_status['error'] ?? 'Проверяем подключение…').toString(),
    };
    return AlertDialog(
      title: const Text('WhatsApp Business'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (qr is String && qr.startsWith('data:image/png;base64,'))
              Image.memory(
                base64Decode(qr.split(',').last),
                width: 250,
                height: 250,
                semanticLabel: 'QR-код подключения WhatsApp',
              ),
          ],
        ),
      ),
      actions: [
        if (state == 'idle' || state == 'error')
          FilledButton(
            onPressed: () => _refresh(connect: true),
            child: const Text('Подключить'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
      ],
    );
  }
}
