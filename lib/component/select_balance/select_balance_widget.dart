import '/design/screen_heading.dart';
import '/utils/kazakhstan_phone_formatter.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '/design/mtaxi_theme.dart';
import '/flutter_flow/internationalization.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '/auth/backend_auth/auth_util.dart';
import '/backend/backend_calls/backend_calls.dart';

class SelectBalanceWidget extends StatefulWidget {
  const SelectBalanceWidget({super.key, this.passenger = false});
  final bool passenger;
  @override
  State<SelectBalanceWidget> createState() => _SelectBalanceWidgetState();
}

class _SelectBalanceWidgetState extends State<SelectBalanceWidget>
    with WidgetsBindingObserver {
  final _amount = TextEditingController();
  final _phone = TextEditingController(text: '+7');
  String _requestKey = const Uuid().v4();
  String? _fingerprint;
  String? _paymentId;
  String? _paymentUrl;
  String? _paymentProvider;
  String? _error;
  String _status = 'pending';
  bool _automatic = false;
  String? _bankState, _invoiceStatus, _createState, _automationError;
  bool _busy = false;
  bool _restoring = true;
  bool _uncertain = false;
  bool _autoOpenKaspi = false;
  late final String _storageKey;

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _storageKey,
        jsonEncode({
          'key': _requestKey,
          'amount': _amount.text,
          'phone': _phone.text,
          'fingerprint': _fingerprint,
          'paymentId': _paymentId,
          'paymentUrl': _paymentUrl,
          'paymentProvider': _paymentProvider,
          'status': _status,
          'automatic': _automatic
        }));
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null) {
        final saved = jsonDecode(raw) as Map;
        if (!mounted) return;
        _requestKey = saved['key'] as String;
        _amount.text = saved['amount'] as String;
        _phone.text = saved['phone'] as String;
        _fingerprint = saved['fingerprint'] as String?;
        _paymentId = saved['paymentId'] as String?;
        _paymentUrl = saved['paymentUrl'] as String?;
        _paymentProvider = saved['paymentProvider'] as String?;
        _status = saved['status'] as String? ?? 'pending';
        _automatic = saved['automatic'] == true;
        _uncertain = _paymentId == null;
        if (_paymentId != null) {
          _timer =
              Timer.periodic(const Duration(seconds: 10), (_) => _refresh());
        }
      }
    } catch (_) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_storageKey);
    } finally {
      if (mounted) {
        setState(() => _restoring = false);
        if (_paymentId != null) unawaited(_refresh());
      }
    }
  }

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _storageKey =
        'mtaxi_topup_${currentUserUid}_${widget.passenger ? 'passenger' : 'driver'}';
    _phone.value = const KazakhstanPhoneFormatter().formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(text: currentUserDocument?.phoneNumber ?? ''));
    _restore();
  }

  Future<void> _submit() async {
    if (_busy || _restoring) return;
    final amount = double.tryParse(_amount.text.replaceAll(',', '.').trim());
    if (amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        (widget.passenger &&
            (amount != amount.truncateToDouble() || amount > 1000000))) {
      setState(() => _error = widget.passenger
          ? 'Введите целую сумму от 1 до 1 000 000 ₸'
          : 'Введите корректную сумму');
      return;
    }
    final fingerprint = '$amount:${_phone.text.trim()}';
    if (_fingerprint != null && _fingerprint != fingerprint) {
      _requestKey = const Uuid().v4();
    }
    _fingerprint = fingerprint;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Persist before sending so closing/reopening after a lost response reuses the same request.
      _uncertain = true;
      await _persist();
      final response = await makeCloudCall(
          widget.passenger
              ? 'createPassengerTopUpPayment'
              : 'createDriverTopUpPayment',
          {
            'amount': amount,
            'kaspiPhone': _phone.text.trim(),
            'method': 'kaspi_qr',
            'idempotencyKey': _requestKey,
          },
          timeout: const Duration(seconds: 45));
      if (response['success'] != true) {
        final code = (response['code'] ?? '').toString();
        if (code == 'PAYMENT_AMOUNT_INVALID' ||
            code == 'KASPI_PHONE_INVALID' ||
            code == 'DRIVER_PROFILE_REQUIRED') {
          _uncertain = false;
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(_storageKey);
        }
        throw Exception(response['error'] ??
            'Ответ не подтверждён. Повторите проверку этой заявки.');
      }
      if (!mounted) return;
      setState(() {
        _paymentId = response['paymentId']?.toString();
        _status = response['paymentStatus']?.toString() ?? 'pending';
        _readInvoiceStatus(response);
        _uncertain = false;
      });
      await _persist();
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 10), (_) => _refresh());
      _autoOpenKaspi = true;
      await _openKaspiIfReady();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    if (_busy || _paymentId == null) return;
    setState(() => _busy = true);
    try {
      final response = await makeCloudCall(
          'getDriverTopUpPaymentStatus', {'paymentId': _paymentId});
      if (response['success'] != true)
        throw StateError('Не удалось проверить заявку');
      if (mounted)
        setState(() {
          _status = response['paymentStatus'].toString();
          _readInvoiceStatus(response);
          _error = null;
        });
      if (_status == 'success' || _status == 'failed') {
        _timer?.cancel();
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_storageKey);
      } else if (mounted) {
        await _openKaspiIfReady();
      }
    } catch (_) {
      if (mounted)
        setState(() =>
            _error = 'Не удалось обновить статус. Нажмите «Проверить оплату».');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _readInvoiceStatus(Map<String, dynamic> response) {
    _automatic = response['automatic'] == true;
    _paymentUrl = response['paymentUrl']?.toString() ?? _paymentUrl;
    _paymentProvider =
        response['paymentProvider']?.toString() ?? _paymentProvider;
    _bankState = response['bankState']?.toString();
    _invoiceStatus = response['invoiceStatus']?.toString();
    _createState = response['invoiceCreateState']?.toString();
    _automationError = response['automationError']?.toString();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _paymentId != null)
      unawaited(_refresh());
  }

  Future<void> _openKaspiIfReady() async {
    if (!_autoOpenKaspi ||
        _status != 'pending' ||
        _paymentUrl?.isNotEmpty != true ||
        !mounted ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused ||
        ModalRoute.of(context)?.isCurrent == false) return;
    _autoOpenKaspi = false;
    await _openKaspi();
  }

  Future<void> _openKaspi() async {
    final url = Uri.tryParse(_paymentUrl ?? '');
    if (url == null ||
        url.scheme != 'https' ||
        url.host != 'pay.kaspi.kz' ||
        url.userInfo.isNotEmpty) {
      if (mounted)
        setState(() => _error = 'Ссылка для оплаты Kaspi недоступна.');
      return;
    }
    try {
      final opened = await launchUrl(url,
          mode: kIsWeb
              ? LaunchMode.platformDefault
              : LaunchMode.externalApplication,
          webOnlyWindowName: '_self');
      if (!opened && mounted)
        setState(() => _error =
            'Не удалось открыть Kaspi. Скопируйте ссылку или попробуйте ещё раз.');
    } catch (_) {
      if (mounted)
        setState(() => _error =
            'Не удалось открыть Kaspi. Скопируйте ссылку или попробуйте ещё раз.');
    }
  }

  String _paymentMessage() {
    if (_status == 'success')
      return 'Деньги зачислены на баланс.';
    if (_bankState == 'cancelled')
      return 'Деньги не зачислялись.';
    if (_bankState == 'expired')
      return 'Срок оплаты счёта истёк. Деньги не зачислялись.';
    if (_status == 'failed')
      return 'Счёт отклонён или отменён. Деньги не зачислялись.';
    if (_automationError == 'KASPI_PAYMENT_BINDING_MISMATCH')
      return 'Сумма или данные оплаты не совпали. Обратитесь в поддержку; повторно оплачивать не нужно.';
    if (_automationError == 'KASPI_INVOICE_UNLINKED')
      return 'Платёж связан с другой кассой. Обратитесь в поддержку, не создавая повторную оплату.';
    if (_createState == 'unknown' || _createState == 'creating')
      return 'Результат создания платежа уточняется. Не повторяйте оплату. При необходимости обратитесь в поддержку.';
    if (_automationError != null)
      return 'Проверка временно недоступна. Сервер повторит её автоматически. Если счёт уже пришёл, не создавайте новый.';
    if (!_automatic)
      return 'Заявка отправлена. Ожидайте счёт в Kaspi. После оплаты администратор подтвердит пополнение.';
    if (_paymentProvider == 'kaspi_qr')
      return _paymentUrl?.isNotEmpty == true
          ? 'Ссылка готова. Оплатите в Kaspi. После подтверждения банка деньги автоматически поступят на ваш баланс MTaxi.'
          : 'Готовим ссылку для оплаты. Статус обновится автоматически.';
    if (_invoiceStatus == 'sent')
      return 'Оплатите счёт на ${_phone.text} в Kaspi.kz. Деньги зачислятся автоматически после проверки.';
    return 'Выставляем счёт на ${_phone.text}. Статус обновится автоматически.';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _amount.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String tr(String ru, String kk) =>
        FFLocalizations.of(context).getVariableText(ruText: ru, kkText: kk);
    final awaitingInvoice = _createState == 'unknown' ||
        _createState == 'creating';
    final needsReview = _status == 'pending' &&
        (awaitingInvoice || _automationError != null);
    final hasPaymentLink = _paymentUrl?.isNotEmpty == true;
    final (title, icon) = switch ((_paymentId, _status, _bankState)) {
      (null, _, _) => (
          tr('Пополнение баланса', 'Теңгерімді толықтыру'),
          Icons.account_balance_wallet_outlined
        ),
      (_, 'success', _) => (
          tr('Счёт оплачен', 'Шот төленді'),
          Icons.check_circle_outline
        ),
      (_, _, 'expired') => (
          tr('Срок оплаты истёк', 'Төлем мерзімі аяқталды'),
          Icons.timer_off_outlined
        ),
      (_, _, 'cancelled') => (
          tr('Счёт отменён', 'Шот жойылды'),
          Icons.cancel_outlined
        ),
      (_, 'failed', _) => (
          tr('Оплата отклонена', 'Төлем қабылданбады'),
          Icons.error_outline
        ),
      _ when _automationError == 'KASPI_PAYMENT_BINDING_MISMATCH' => (
          tr('Нужно проверить платёж', 'Төлемді тексеру қажет'),
          Icons.error_outline
        ),
      _ when _automationError == 'KASPI_INVOICE_UNLINKED' => (
          tr('Не удалось сверить счёт', 'Шотты салыстыру мүмкін болмады'),
          Icons.error_outline
        ),
      _ when awaitingInvoice => (
          tr('Статус счёта уточняется', 'Шот мәртебесі анықталуда'),
          Icons.schedule
        ),
      _ when _automationError != null => (
          tr('Проверка временно недоступна', 'Тексеру уақытша қолжетімсіз'),
          Icons.sync_problem
        ),
      _ when hasPaymentLink => (
          tr('Ссылка на оплату готова', 'Төлем сілтемесі дайын'),
          Icons.link
        ),
      _ when _invoiceStatus == 'sent' => (
          tr('Счёт выставлен', 'Шот қойылды'),
          Icons.receipt_long_outlined
        ),
      _ when _automatic => (
          tr('Проверяем оплату', 'Төлемді тексеріп жатырмыз'),
          Icons.schedule
        ),
      _ => (
          tr('Заявка отправлена', 'Өтінім жіберілді'),
          Icons.receipt_long_outlined
        ),
    };
    final section = needsReview
        ? tr('УТОЧНЕНИЕ СТАТУСА', 'МӘРТЕБЕНІ АНЫҚТАУ')
        : _paymentId != null && _automatic
            ? tr('АВТОМАТИЧЕСКОЕ ПОПОЛНЕНИЕ', 'АВТОМАТТЫ ТОЛЫҚТЫРУ')
            : tr('ОПЛАТА И БОНУСЫ', 'ТӨЛЕМ ЖӘНЕ БОНУСТАР');
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
          child: Align(
              alignment: Alignment.topCenter,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Align(
                            alignment: Alignment.centerLeft,
                            child: MTaxiBrand(compact: true)),
                        const SizedBox(height: 12),
                        MTaxiScreenHeading(
                          icon: icon,
                          section: section,
                          title: title,
                          description: _paymentId == null ? null : _paymentMessage(),
                        ),
                        const SizedBox(height: 10),
                        if (_paymentId == null) ...[
                          Text(tr(
                            'Укажите номер Kaspi и сумму. Баланс обновится после подтверждения оплаты.',
                            'Kaspi нөмірін және соманы көрсетіңіз. Төлем расталғаннан кейін теңгерім жаңартылады.',
                          )),
                          const SizedBox(height: 9),
                          TextField(
                              key: const ValueKey('kaspi-topup-amount'),
                              controller: _amount,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              enabled: !_busy && !_uncertain && !_restoring,
                              decoration: InputDecoration(
                                  labelText: tr('Сумма пополнения, ₸',
                                      'Толықтыру сомасы, ₸'))),
                          const SizedBox(height: 7),
                          TextField(
                              key: const ValueKey('kaspi-topup-phone'),
                              controller: _phone,
                              keyboardType: TextInputType.phone,
                              inputFormatters: const [
                                KazakhstanPhoneFormatter()
                              ],
                              enabled: !_busy && !_uncertain && !_restoring,
                              decoration: InputDecoration(
                                  labelText: tr('Номер Kaspi', 'Kaspi нөмірі'),
                                  hintText: '+7XXXXXXXXXX')),
                          const SizedBox(height: 8),
                          FilledButton(
                              onPressed: _busy || _restoring ? null : _submit,
                              child: Text(_busy
                                  ? tr('Отправляем…', 'Жіберілуде…')
                                  : _uncertain
                                      ? tr('Повторить проверку заявки',
                                          'Өтінімді қайта тексеру')
                                      : tr('Пополнить баланс',
                                          'Теңгерімді толықтыру'))),
                        ] else ...[
                          MTaxiCard(
                            padding: const EdgeInsets.all(10),
                            color: MTaxiDesign.selected(context),
                            child: Row(children: [
                              Expanded(
                                child: Text(_status == 'success'
                                    ? tr('Зачислено', 'Есепке алынды')
                                    : tr('Сумма пополнения', 'Толықтыру сомасы')),
                              ),
                              Text('${_amount.text} ₸',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 19)),
                            ]),
                          ),
                          const SizedBox(height: 7),
                          if (_status == 'pending' &&
                              _paymentUrl?.isNotEmpty == true) ...[
                            FilledButton(
                                onPressed: _busy ? null : _openKaspi,
                                child: Text(tr('Открыть Kaspi для оплаты',
                                    'Төлеу үшін Kaspi ашу'))),
                            TextButton(
                                onPressed: () => Clipboard.setData(
                                    ClipboardData(text: _paymentUrl!)),
                                child: Text(tr(
                                    'Копировать ссылку', 'Сілтемені көшіру'))),
                          ],
                          if (_status == 'pending')
                            TextButton(
                                onPressed: _busy ? null : _refresh,
                                child: Text(
                                    tr('Проверить оплату', 'Төлемді тексеру'))),
                          if (_status == 'success' || _status == 'failed')
                            TextButton(
                                onPressed: () {
                                  setState(() {
                                    _paymentId = null;
                                    _paymentUrl = null;
                                    _paymentProvider = null;
                                    _requestKey = const Uuid().v4();
                                    _fingerprint = null;
                                    _status = 'pending';
                                    _automatic = false;
                                    _bankState = null;
                                    _invoiceStatus = null;
                                    _createState = null;
                                    _automationError = null;
                                  });
                                },
                                child: Text(
                                    tr('Новое пополнение', 'Жаңа толықтыру'))),
                        ],
                        if (_uncertain)
                          Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(tr(
                                  'Ответ ещё не подтверждён. Повторная проверка использует ту же заявку; сумма и номер сохранены.',
                                  'Жауап әлі расталмады. Қайта тексеру сол өтінімді қолданады; сома мен нөмір сақталған.'))),
                        if (_error != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(_error!,
                                  style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error))),
                        TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(tr('Закрыть', 'Жабу'))),
                      ]),
                ),
              ))),
    );
  }
}
