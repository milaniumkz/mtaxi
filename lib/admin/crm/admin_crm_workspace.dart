import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '/admin/admin_period.dart';
import '/admin/whatsapp/whatsapp_dialog.dart';
import '/backend/backend_calls/backend_calls.dart';
import '/flutter_flow/flutter_flow_util.dart' show formatAppCurrency;
import 'download_csv.dart';

typedef Json = Map<String, dynamic>;

Future<Json> _request(String name, [Json params = const {}]) async {
  final result = await makeCloudCall(name, params);
  if (result['success'] != true) {
    throw StateError('${result['error'] ?? 'Запрос не выполнен'}');
  }
  return result;
}

Json _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Json> _rows(dynamic value) =>
    value is List ? value.whereType<Map>().map(_map).toList() : [];
String _text(dynamic value) => value?.toString() ?? '—';
String _money(dynamic value) =>
    value is num ? formatAppCurrency(value.toDouble()) : '—';

String _stamp(dynamic value) {
  final time = DateTime.tryParse(_text(value));
  if (time == null) return '—';
  final local = time.toUtc().add(const Duration(hours: 5));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}.${two(local.month)}.${local.year} '
      '${two(local.hour)}:${two(local.minute)}';
}

const _labels = {
  'view': 'Просмотр',
  'balance': 'Корректировка баланса',
  'moderation': 'Модерация',
  'open': 'Открыт',
  'working': 'В работе',
  'resolved': 'Решён',
  'matched': 'Сверено',
  'mismatch': 'Расхождение',
  'manual': 'Нужна ручная сверка',
  'unknown_cash': 'Денежная часть неизвестна',
  'paid': 'Оплачено',
  'pending': 'Ожидается',
  'confirmed': 'Подтверждено',
  'success': 'Подтверждено',
  'approved': 'Одобрено',
  'failed': 'Отклонено',
  'cancelled': 'Отменено',
  'rejected': 'Отклонено',
  'expired': 'Срок истёк',
  'unverified': 'Требуется проверка',
  'payment': 'Пополнение',
  'withdrawal': 'Выплата',
  'commission': 'Комиссия',
  'cash': 'Наличные',
  'wallet': 'Кошелёк MTaxi',
  'kaspi_manual': 'Счёт Kaspi',
  'kaspi_qr': 'Kaspi QR',
  'ido': 'IDO',
  'order_commission': 'Списание комиссии',
  'order_commission_refund': 'Возврат комиссии',
  'driver_top_up': 'Пополнение кошелька',
  'driver_withdrawal': 'Вывод средств',
  'admin_balance_set': 'Корректировка баланса',
  'passenger_trip_payment': 'Оплата поездки',
  'daily_driver_bonus': 'Бонус за поездки',
  'driver_welcome_bonus': 'Приветственный бонус',
  'enabled': 'Активно',
  'disabled': 'Отключено',
  'ready': 'Подключён',
  'connecting': 'Подключается',
  'qr': 'Ожидается сканирование',
  'pairing': 'Ожидается сканирование',
  'error': 'Ошибка',
  'idle': 'Ожидает подключения',
  'cancel': 'Отмена заказа',
  'complete': 'Завершение заказа',
  'reopen': 'Возврат заказа в очередь',
  'setstatus': 'Изменение статуса',
  'admin': 'Администратор',
  'passenger': 'Пассажир',
  'driver': 'Водитель',
};
String _label(dynamic value) => _labels[value] ?? '—';
String _orderStatus(dynamic value) =>
    const {
      0: 'Поиск водителя',
      1: 'В обработке',
      2: 'Водитель назначен',
      3: 'Водитель прибыл',
      4: 'В поездке',
      5: 'Завершён',
      6: 'Отменён',
      7: 'Срок поиска истёк',
    }[value] ??
    '—';

Future<void> openCrmWorkspace(BuildContext context) =>
    context.pushNamed<void>(AdminCrmWorkspace.routeName);

Future<void> openCrmProfile(BuildContext context, String id) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _CrmDetail(id: id, profile: true)));

Future<void> openCrmOrder(BuildContext context, String id) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _CrmDetail(id: id, profile: false)));

class AdminCrmWorkspace extends StatelessWidget {
  const AdminCrmWorkspace({super.key});

  static const routeName = 'adminCrm';
  static const routePath = '/admin/crm';
  @override
  Widget build(BuildContext context) => const DefaultTabController(
      length: 4,
      initialIndex: 1,
      child: Scaffold(
        appBar: _WorkspaceBar(),
        body: TabBarView(children: [
          _Finance(),
          _Incidents(),
          _Health(),
          _Access(),
        ]),
      ));
}

class _WorkspaceBar extends StatelessWidget implements PreferredSizeWidget {
  const _WorkspaceBar();
  @override
  Size get preferredSize => const Size.fromHeight(104);
  @override
  Widget build(BuildContext context) => AppBar(
      title: const Text('Рабочее пространство'),
      bottom: const TabBar(isScrollable: true, tabs: [
        Tab(text: 'Сверка'),
        Tab(text: 'Инциденты'),
        Tab(text: 'Состояние служб'),
        Tab(text: 'Права'),
      ]));
}

Widget _page(List<Widget> children) =>
    ListView(padding: const EdgeInsets.all(20), children: children);

Widget _load(
        Future<Json> future, VoidCallback retry, Widget Function(Json) build) =>
    FutureBuilder<Json>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data;
          if (data == null) {
            return Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${snapshot.error ?? 'Не удалось загрузить'}'
                  .replaceFirst('Bad state: ', '')),
              TextButton(onPressed: retry, child: const Text('Повторить')),
            ]));
          }
          return build(data);
        });

class _Finance extends StatefulWidget {
  const _Finance();
  @override
  State<_Finance> createState() => _FinanceState();
}

class _FinanceState extends State<_Finance> {
  AdminPeriod _period = AdminPeriod.days(7, 'Неделя');
  String _city = '', _method = '', _kind = '', _status = '';
  int _offset = 0;
  bool _busy = false;
  late Future<Json> _future = _request('adminCrmFinance', _query);
  Json get _query => {
        ..._period.query,
        'city': _city,
        'method': _method,
        'kind': _kind,
        'status': _status,
        'offset': _offset,
        'limit': 50
      };

  void _refresh([VoidCallback? update]) => setState(() {
        update?.call();
        _future = _request('adminCrmFinance', _query);
      });

  Widget _filter(String label, String current, Map<String, String> options,
          ValueChanged<String> change) =>
      SizedBox(
          width: 195,
          child: DropdownButtonFormField<String>(
            initialValue: current,
            decoration: InputDecoration(labelText: label),
            isExpanded: true,
            items: [
              const DropdownMenuItem(value: '', child: Text('Все')),
              for (final entry in options.entries)
                DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (value) => _refresh(() {
              _offset = 0;
              change(value ?? '');
            }),
          ));

  Future<void> _export(Json report) async {
    setState(() => _busy = true);
    try {
      final query = {..._query, 'limit': 200};
      final rows = <Json>[];
      for (var offset = 0; offset < (report['count'] as int); offset += 200) {
        final page =
            await _request('adminCrmFinance', {...query, 'offset': offset});
        rows.addAll(_rows(page['rows']));
        if (!mounted) return;
      }
      final totals = _map(report['totals']);
      final cells = <List<dynamic>>[
        ['Период', _stamp(query['from']), _stamp(query['to'])],
        [
          'Денежная комиссия',
          totals['cash'],
          'Пополнения',
          totals['payments'],
          'Выплаты',
          totals['withdrawals'],
          'Расхождения',
          totals['mismatches'],
          'Комиссии без разбивки',
          totals['unknown']
        ],
        [
          'Дата',
          'Операция',
          'Номер',
          'Город',
          'Способ',
          'Сумма',
          'Проводка',
          'Денежная часть',
          'Состояние MTaxi',
          'Состояние банка',
          'Сверка'
        ],
        for (final row in rows)
          [
            _stamp(row['time']),
            _label(row['kind']),
            row['id'],
            row['city'],
            _label(row['method']),
            row['amount'],
            row['ledger'],
            row['cash'],
            _label(row['state']),
            _label(row['bank']),
            _label(row['status']),
          ],
      ];
      String escape(dynamic value) {
        var text = value?.toString() ?? '';
        if (value is String && RegExp(r'^\s*[=+@-]').hasMatch(text))
          text = "'$text";
        return '"${text.replaceAll('"', '""')}"';
      }

      final csv = cells.map((row) => row.map(escape).join(';')).join('\r\n');
      if (!downloadCsv('mtaxi-finance.csv', csv)) {
        await Clipboard.setData(ClipboardData(text: csv));
      }
    } catch (error) {
      if (mounted) _toast(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check(Json row) async {
    setState(() => _busy = true);
    try {
      await _request('adminCrmCheckPayment', {'id': row['id']});
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) _toast(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _manualCheck(Json row) async {
    var amount = '${row['amount'] ?? ''}';
    var reference = '${row['reference'] ?? ''}';
    final fields = await showDialog<Json>(
        context: context,
        builder: (dialog) => AlertDialog(
              scrollable: true,
              title: const Text('Сверка по банковской выписке'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(
                    initialValue: amount,
                    onChanged: (value) => amount = value,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'Сумма по выписке в тенге')),
                TextFormField(
                    initialValue: reference,
                    onChanged: (value) => reference = value,
                    maxLength: 120,
                    decoration: const InputDecoration(
                        labelText: 'Номер банковской операции')),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: const Text('Отмена')),
                FilledButton(
                    onPressed: () => Navigator.pop(dialog, <String, dynamic>{
                          'id': row['id'],
                          'kind': row['kind'],
                          'amount': amount,
                          'reference': reference,
                        }),
                    child: const Text('Записать')),
              ],
            ));
    if (fields == null || !mounted) return;
    try {
      await _request('adminCrmRecordReconciliation', fields);
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) _toast(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => _load(_future, _refresh, (report) {
        final totals = _map(report['totals']);
        final count = report['count'] as int;
        return _page([
          AdminPeriodPicker(
              period: _period,
              onChanged: (value) => _refresh(() {
                    _period = value;
                    _offset = 0;
                  })),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 8, children: [
            _filter(
                'Город',
                _city,
                {for (final city in report['cities']) '$city': '$city'},
                (v) => _city = v),
            _filter(
                'Способ',
                _method,
                {
                  for (final method in report['methods'])
                    '$method': _labels[method] ?? 'Другой способ'
                },
                (v) => _method = v),
            _filter(
                'Операция',
                _kind,
                {
                  for (final k in ['payment', 'withdrawal', 'commission'])
                    k: _label(k)
                },
                (v) => _kind = v),
            _filter(
                'Сверка',
                _status,
                {
                  for (final k in [
                    'matched',
                    'mismatch',
                    'manual',
                    'unknown_cash'
                  ])
                    k: _label(k)
                },
                (v) => _status = v),
          ]),
          const SizedBox(height: 16),
          Wrap(spacing: 12, runSpacing: 8, children: [
            Chip(label: Text('Денежная комиссия ${_money(totals['cash'])}')),
            Chip(
                label: Text(
                    'Пополнения по проводкам ${_money(totals['payments'])}')),
            Chip(
                label: Text(
                    'Выплаты по проводкам ${_money(totals['withdrawals'])}')),
            Chip(label: Text('Расхождения ${totals['mismatches']}')),
            Chip(label: Text('Без разбивки ${totals['unknown']}')),
            OutlinedButton.icon(
                onPressed: _busy ? null : () => _export(report),
                icon: const Icon(Icons.download),
                label: const Text('Скачать таблицу')),
          ]),
          const Divider(height: 32),
          if (count == 0) const Text('Операций за выбранный период нет'),
          for (final row in _rows(report['rows']))
            ListTile(
              title: Text(
                  '${_label(row['kind'])} · ${_money(row['amount'])} · ${_label(row['status'])}'),
              subtitle: Text(
                  '${_stamp(row['time'])} · ${_text(row['city'])} · ${_label(row['method'])}\n'
                  'Номер ${row['id']} · MTaxi ${_label(row['state'])} · банк ${_label(row['bank'])}\n'
                  'Проводка ${_money(row['ledger'])} · деньгами ${_money(row['cash'])} · проверено ${_stamp(row['checkedAt'])}'),
              onTap: row['orderId'] is String
                  ? () => openCrmOrder(context, row['orderId'])
                  : null,
              trailing: row['canCheck'] == true
                  ? TextButton(
                      onPressed: _busy ? null : () => _check(row),
                      child: const Text('Сверить с Kaspi'))
                  : row['canRecord'] == true
                      ? TextButton(
                          onPressed: () => _manualCheck(row),
                          child: const Text('Сверить по выписке'))
                      : null,
            ),
          if (count > 50)
            Row(children: [
              IconButton(
                  tooltip: 'Предыдущая страница',
                  icon: const Icon(Icons.chevron_left),
                  onPressed:
                      _offset > 0 ? () => _refresh(() => _offset -= 50) : null),
              Text(
                  '${_offset + 1}–${(_offset + 50).clamp(0, count)} из $count'),
              IconButton(
                  tooltip: 'Следующая страница',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _offset + 50 < count
                      ? () => _refresh(() => _offset += 50)
                      : null),
            ]),
        ]);
      });
}

void _toast(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$error'.replaceFirst('Bad state: ', ''))));
}

class _Incidents extends StatefulWidget {
  const _Incidents();
  @override
  State<_Incidents> createState() => _IncidentsState();
}

class _IncidentsState extends State<_Incidents> {
  late Future<Json> _future = _request('adminCrmIncidents');
  late final Future<Json> _access = _request('adminCrmAccess');
  bool _showResolved = false;

  void _refresh() => setState(() => _future = _request('adminCrmIncidents'));

  Future<void> _edit(Json row, List<Json> admins) async {
    var note = '';
    var status = _text(row['status']);
    var owner = admins.any((admin) => admin['id'] == row['owner'])
        ? _text(row['owner'])
        : '';
    final result = await showDialog<Json>(
      context: context,
      builder: (dialog) => StatefulBuilder(
          builder: (context, change) => AlertDialog(
                scrollable: true,
                title: const Text('Обновить инцидент'),
                content: SizedBox(
                    width: 420,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButtonFormField<String>(
                          initialValue: status,
                          decoration:
                              const InputDecoration(labelText: 'Статус'),
                          items: [
                            for (final s in ['open', 'working', 'resolved'])
                              DropdownMenuItem(value: s, child: Text(_label(s)))
                          ],
                          onChanged: (value) =>
                              change(() => status = value ?? status)),
                      DropdownButtonFormField<String>(
                          initialValue: owner,
                          decoration:
                              const InputDecoration(labelText: 'Ответственный'),
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('Не назначен')),
                            for (final admin in admins)
                              DropdownMenuItem(
                                  value: _text(admin['id']),
                                  child: Text(_text(admin['name'])))
                          ],
                          onChanged: (value) =>
                              change(() => owner = value ?? '')),
                      TextField(
                          onChanged: (value) => note = value,
                          maxLength: 1000,
                          minLines: 2,
                          maxLines: 4,
                          decoration:
                              const InputDecoration(labelText: 'Комментарий')),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialog, <String, dynamic>{
                            'id': row['id'],
                            'version': row['version'],
                            'status': status,
                            'owner': owner,
                            'note': note,
                          }),
                      child: const Text('Сохранить')),
                ],
              )),
    );
    if (result == null || !mounted) return;
    try {
      await _request('adminCrmUpdateIncident', result);
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) _toast(context, error);
    }
  }

  void _openTarget(Json incident) {
    final target = _text(incident['target']);
    if (target.startsWith('payment/')) {
      context.pushNamed('adminCollection', queryParameters: {
        'collection': 'payments',
        'query': target.substring('payment/'.length),
      });
    } else if (incident['type'] == 'WHATSAPP_DISCONNECTED') {
      showDialog<void>(
          context: context, builder: (_) => const WhatsAppDialog());
    } else if (incident['type'] == 'ADMIN_PUSH_FAILED') {
      context.pushNamed('adminNotifications');
    } else {
      context.pushNamed('adminSupportChats');
    }
  }

  @override
  Widget build(BuildContext context) => _load(
      _future,
      _refresh,
      (data) => FutureBuilder<Json>(
          future: _access,
          builder: (context, access) {
            final canEdit = (access.data?['permissions'] as List?)
                    ?.contains('moderation') ??
                false;
            final admins = _rows(data['admins']);
            final incidents = _rows(data['incidents'])
                .where((e) => _showResolved || e['status'] != 'resolved');
            String owner(dynamic id) => admins
                .firstWhere((admin) => admin['id'] == id,
                    orElse: () => const {'name': 'Не назначен'})['name']
                .toString();
            return _page([
              Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Обновить')),
                    FilterChip(
                        label: const Text('Показывать решённые'),
                        selected: _showResolved,
                        onSelected: (value) =>
                            setState(() => _showResolved = value)),
                  ]),
              const SizedBox(height: 12),
              if (incidents.isEmpty) const Text('Открытых инцидентов нет'),
              for (final row in incidents)
                Card(
                    child: ExpansionTile(
                  leading: Icon(row['critical'] == true
                      ? Icons.error_outline
                      : Icons.info_outline),
                  title: Text(_text(row['title'])),
                  subtitle: Text(
                      '${_label(row['status'])} · ${owner(row['owner'])} · '
                      'Повторений ${row['count']} · ${_stamp(row['updatedAt'])}'),
                  childrenPadding: const EdgeInsets.all(12),
                  children: [
                    if (row['body'] != null) Text(_text(row['body'])),
                    Wrap(spacing: 8, children: [
                      TextButton(
                          onPressed: () => _openTarget(row),
                          child: const Text('Открыть связанную операцию')),
                      if (canEdit)
                        TextButton(
                            onPressed: () => _edit(row, admins),
                            child: const Text('Статус и ответственный')),
                    ]),
                    for (final entry in _rows(row['history']))
                      ListTile(
                          title: Text(
                              '${_label(entry['status'])} · ${owner(entry['owner'])}'),
                          subtitle: Text(
                              '${_stamp(entry['time'])}\n${_text(entry['note'])}')),
                  ],
                )),
            ]);
          }));
}

class _Health extends StatefulWidget {
  const _Health();
  @override
  State<_Health> createState() => _HealthState();
}

class _HealthState extends State<_Health> {
  late Future<Json> _future = _request('adminCrmHealth');
  void _refresh() => setState(() => _future = _request('adminCrmHealth'));
  @override
  Widget build(BuildContext context) => _load(_future, _refresh, (data) {
        final kaspi = _map(data['kaspi']);
        final push = _map(data['push']);
        return _page([
          ListTile(
              title: const Text('Состояние служб'),
              subtitle: Text('Снимок ${_stamp(data['checkedAt'])}'),
              trailing: IconButton(
                  tooltip: 'Обновить',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh))),
          ListTile(
              leading: const Icon(Icons.storage_outlined),
              title: const Text('База данных'),
              subtitle: Text(data['database'] == true
                  ? 'Доступна'
                  : 'Требуется проверка')),
          ListTile(
              leading: const Icon(Icons.chat_outlined),
              title: const Text('WhatsApp'),
              subtitle: Text(_label(data['whatsapp']))),
          ListTile(
              leading: const Icon(Icons.payments_outlined),
              title: const Text('Kaspi'),
              subtitle: Text(
                  '${kaspi['enabled'] != true ? 'Отключён' : kaspi['active'] == false ? 'Ошибка подключения' : kaspi['connected'] == true ? 'Подключён' : 'Требуется подключение'}\n'
                  'Последняя проверка связи ${_stamp(kaspi['checkedAt'])}')),
          ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: const Text('Доставка уведомлений'),
              subtitle: Text(
                  'В очереди ${push['pending']} · за 24 часа отправлено ${push['sent']} · ошибок ${push['failed']}\n'
                  'Самое старое в очереди ${_stamp(push['oldest'])}')),
        ]);
      });
}

class _Access extends StatefulWidget {
  const _Access();
  @override
  State<_Access> createState() => _AccessState();
}

class _AccessState extends State<_Access> {
  late Future<Json> _future = _request('adminCrmAccess');
  void _refresh() => setState(() => _future = _request('adminCrmAccess'));

  Future<void> _edit(Json account) async {
    const keys = ['view', 'balance', 'moderation'];
    var full = account['permissions'] == null;
    final selected =
        ((account['permissions'] as List?) ?? keys).cast<String>().toSet();
    final result = await showDialog<Json>(
      context: context,
      builder: (dialog) => StatefulBuilder(
          builder: (context, change) => AlertDialog(
                title: Text(_text(account['name'])),
                content: SizedBox(
                    width: 420,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      SwitchListTile(
                          title: const Text('Полный доступ'),
                          value: full,
                          onChanged: (value) => change(() => full = value)),
                      for (final key in keys)
                        CheckboxListTile(
                            title: Text(_label(key)),
                            value: full || selected.contains(key),
                            onChanged: full
                                ? null
                                : (value) => change(() {
                                      if (value == true) {
                                        selected.add(key);
                                      } else {
                                        selected.remove(key);
                                      }
                                    })),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialog, <String, dynamic>{
                            'id': account['id'],
                            'permissions': full ? null : selected.toList(),
                          }),
                      child: const Text('Сохранить')),
                ],
              )),
    );
    if (result == null || !mounted) return;
    try {
      await _request('adminCrmSetPermissions', result);
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) _toast(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => _load(_future, _refresh, (data) {
        final accounts = _rows(data['admins']);
        final permissions =
            (data['permissions'] as List).map(_label).join(' · ');
        return _page([
          ListTile(
              title: const Text('Ваши права'),
              subtitle: Text(data['full'] == true
                  ? 'Полный доступ'
                  : permissions.isEmpty
                      ? 'Нет разрешений'
                      : permissions)),
          if (data['full'] == true && accounts.isEmpty)
            const ListTile(title: Text('Других администраторов нет')),
          for (final account in accounts)
            ListTile(
                title: Text(_text(account['name'])),
                subtitle: Text(account['permissions'] == null
                    ? 'Полный доступ'
                    : (account['permissions'] as List).map(_label).join(' · ')),
                trailing: IconButton(
                    tooltip: 'Изменить права',
                    onPressed: () => _edit(account),
                    icon: const Icon(Icons.manage_accounts_outlined))),
        ]);
      });
}

class _CrmDetail extends StatefulWidget {
  const _CrmDetail({required this.id, required this.profile});
  final String id;
  final bool profile;

  @override
  State<_CrmDetail> createState() => _CrmDetailState();
}

class _CrmDetailState extends State<_CrmDetail> {
  late Future<Json> _future = _fetch();
  late final Future<Json> _access = _request('adminCrmAccess');
  int _offset = 0;

  Future<Json> _fetch() => _request(
      widget.profile ? 'adminCrmProfile' : 'adminCrmOrder',
      {'id': widget.id, 'offset': _offset, 'limit': 50});
  void _refresh() => setState(() => _future = _fetch());

  Future<void> _balance(Json profile) async {
    var amount = '${profile['balance'] ?? 0}';
    var reason = '';
    final input = await showDialog<Json>(
        context: context,
        builder: (dialog) => AlertDialog(
              scrollable: true,
              title: const Text('Корректировка баланса'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextFormField(
                    initialValue: amount,
                    onChanged: (value) => amount = value,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true, signed: true),
                    decoration: const InputDecoration(
                        labelText: 'Новый баланс в тенге')),
                TextFormField(
                    initialValue: reason,
                    onChanged: (value) => reason = value,
                    maxLength: 500,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                        labelText: 'Основание корректировки')),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: const Text('Отмена')),
                FilledButton(
                    onPressed: () => Navigator.pop(dialog, <String, dynamic>{
                          'targetBalance': amount.trim(),
                          'reason': reason,
                        }),
                    child: const Text('Сохранить')),
              ],
            ));
    if (input == null || !mounted) return;
    try {
      await _request('adminTopUpDriverBalance', {
        ...input,
        'userDocPath': 'users/${widget.id}',
        'expectedBalance': profile['balance'] ?? 0
      });
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) _toast(context, error);
    }
  }

  Widget _profile(Json data) {
    final profile = _map(data['profile']);
    final count = data['count'] as int;
    return _page([
      FutureBuilder<Json>(
          future: _access,
          builder: (context, access) => ListTile(
              title: Text(_text(profile['name'])),
              subtitle: Text(
                  '${_text(profile['phone'])} · ${_text(profile['city'])} · Баланс ${_money(profile['balance'])}'),
              trailing:
                  (access.data?['permissions'] as List?)?.contains('balance') ==
                          true
                      ? TextButton(
                          onPressed: () => _balance(profile),
                          child: const Text('Изменить баланс'))
                      : null)),
      const Divider(),
      if (count == 0) const Text('Событий по пользователю нет'),
      for (final entry in _rows(data['items']))
        ListTile(
          leading: Icon(switch (entry['kind']) {
            'order' => Icons.route,
            'support' => Icons.chat_outlined,
            'ledger' => Icons.receipt_long_outlined,
            _ => Icons.devices_outlined,
          }),
          title: Text(switch (entry['kind']) {
            'order' => _text(entry['title']),
            'support' => 'Обращение в поддержку',
            'ledger' => _labels[entry['title']] ?? 'Операция кошелька',
            _ => 'Устройство',
          }),
          subtitle: Text(
              '${_stamp(entry['time'])} · ${entry['kind'] == 'order' ? _orderStatus(entry['status']) : entry['kind'] == 'support' ? _text(entry['title']) : _label(entry['status'])}'),
          trailing:
              entry['amount'] != null ? Text(_money(entry['amount'])) : null,
          onTap: entry['kind'] == 'order'
              ? () => openCrmOrder(context, _text(entry['id']))
              : entry['kind'] == 'support'
                  ? () => context.pushNamed('adminSupportChat',
                      queryParameters: {'chatDocPath': 'chats/${entry['id']}'})
                  : null,
        ),
      if (count > 50)
        Row(children: [
          IconButton(
              tooltip: 'Предыдущая страница',
              icon: const Icon(Icons.chevron_left),
              onPressed: _offset > 0
                  ? () {
                      _offset -= 50;
                      _refresh();
                    }
                  : null),
          Text('${_offset + 1}–${(_offset + 50).clamp(0, count)} из $count'),
          IconButton(
              tooltip: 'Следующая страница',
              icon: const Icon(Icons.chevron_right),
              onPressed: _offset + 50 < count
                  ? () {
                      _offset += 50;
                      _refresh();
                    }
                  : null),
        ]),
    ]);
  }

  Widget _order(Json data) {
    final order = _map(data['order']);
    return _page([
      ListTile(
        title: Text('${_text(order['from'])} → ${_text(order['to'])}'),
        subtitle: Text(
            '${_orderStatus(order['status'])} · ${_money(order['price'])}'),
      ),
      if (order['cancelledBy'] != null)
        ListTile(
            title: const Text('Отмена'),
            subtitle: Text(
                '${_label(order['cancelledBy'])} · ${order['reason']?.toString().isNotEmpty == true ? order['reason'] : 'Причина не указана'}')),
      Wrap(spacing: 8, children: [
        if (order['passenger'] is String &&
            (order['passenger'] as String).isNotEmpty)
          TextButton(
              onPressed: () => openCrmProfile(context, order['passenger']),
              child: const Text('Пассажир')),
        if (order['driver'] is String && (order['driver'] as String).isNotEmpty)
          TextButton(
              onPressed: () => openCrmProfile(context, order['driver']),
              child: const Text('Водитель')),
      ]),
      const Divider(),
      const ListTile(title: Text('Изменения статуса')),
      for (final event in _rows(data['history']))
        ListTile(
            title: Text(_labels[event['title']] ?? _text(event['title'])),
            subtitle: Text(
                '${_stamp(event['time'])}${event['reason']?.toString().isNotEmpty == true ? ' · ${event['reason']}' : ''}')),
      const Divider(),
      const ListTile(title: Text('Комиссия и возвраты')),
      if (_rows(data['commission']).isEmpty)
        const ListTile(subtitle: Text('Проводок нет')),
      for (final entry in _rows(data['commission']))
        ListTile(
            title:
                Text('${_label(entry['type'])} · ${_money(entry['amount'])}'),
            subtitle: Text(
                '${_stamp(entry['time'])} · деньгами ${_money(entry['cash'])} · бонусами ${_money(entry['bonus'])}')),
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: Text(
                widget.profile ? 'Карточка пользователя' : 'Карточка заказа')),
        body: _load(_future, _refresh, widget.profile ? _profile : _order),
      );
}
