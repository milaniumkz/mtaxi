import '/design/mtaxi_theme.dart';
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
  Widget build(BuildContext context) => Dialog.fullscreen(
        backgroundColor: MTaxiDesign.page(context),
        child: Scaffold(
          appBar: AppBar(
            leading: const BackButton(),
            title: const MTaxiBrand(compact: true),
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: MTaxiCard(
                        padding: const EdgeInsets.all(8),
                        color: MTaxiDesign.selected(context),
                        child: Icon(Icons.lock_outline,
                            size: 22,
                            color: Theme.of(context).colorScheme.primary),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('Код из WhatsApp',
                        style: TextStyle(
                            fontSize: 29, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    const Text('Введите код, отправленный на ваш номер.'),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _code,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      maxLength: 4,
                      decoration:
                          const InputDecoration(labelText: 'Код подтверждения'),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _submit(),
                    ),
                    FilledButton(
                      onPressed: _code.text.length == 4 ? _submit : null,
                      child: const Text('Подтвердить'),
                    ),
                    const SizedBox(height: 6),
                    OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Отмена'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
