import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class WhatsAppCodeDialog extends StatefulWidget {
  const WhatsAppCodeDialog({super.key});

  @override
  State<WhatsAppCodeDialog> createState() => _WhatsAppCodeDialogState();
}

class _WhatsAppCodeDialogState extends State<WhatsAppCodeDialog> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    if (_code.text.length == 4) Navigator.pop(context, _code.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Введите код из WhatsApp'),
    content: TextField(
      controller: _code,
      autofocus: true,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      maxLength: 4,
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        onPressed: _code.text.length == 4 ? _submit : null,
        child: const Text('Подтвердить'),
      ),
    ],
  );
}
