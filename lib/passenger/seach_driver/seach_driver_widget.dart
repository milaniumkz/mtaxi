import '/trips/trip_chat.dart';
import '/design/mtaxi_icon.dart';
import '/design/mtaxi_theme.dart';
import '/design/confirmation_dialog.dart';
import '/design/screen_heading.dart';
import '/design/order_preview.dart';
import '/design/trip_panel.dart';
import '/trips/trip_navigation.dart';
import '/trips/order_offers.dart';
import '/auth/backend_auth/auth_util.dart';
import '/backend/backend.dart';
import '/backend/backend_orders.dart';
import '/backend/backend_calls/backend_calls.dart';
import '/backend/order_state_compat.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/flutter_flow/flutter_flow_widgets.dart';
import 'dart:async';
import '/index.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';

import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'seach_driver_model.dart';
export 'seach_driver_model.dart';

const _mtaxiMint = Color(0xFF104D38);
const _mtaxiLightText = Color(0xFF153228);
const _mtaxiLightMuted = Color(0xFF425B50);
const _mtaxiPlum = Color(0xFF2D3844);

class _PassengerAlertEvent {
  const _PassengerAlertEvent({
    required this.status,
    required this.orderRef,
    required this.message,
    required this.isClosure,
  });

  final int status;
  final DocumentReference orderRef;
  final String message;
  final bool isClosure;
}

class SeachDriverWidget extends StatefulWidget {
  const SeachDriverWidget({
    super.key,
    this.orderDocPath,
  });

  static String routeName = 'seachDriver';
  static String routePath = '/seachDriver';
  final String? orderDocPath;

  @override
  State<SeachDriverWidget> createState() => _SeachDriverWidgetState();
}

class _SeachDriverWidgetState extends State<SeachDriverWidget> {
  late SeachDriverModel _model;
  String? _detailsStreamPath;
  Stream<OrderRecord>? _detailsStream;
  Stream<OrderRecord> _streamForOrder(String path) {
    if (_detailsStreamPath != path || _detailsStream == null) {
      _detailsStreamPath = path;
      _detailsStream = orderDetailsStreamFromBackend(path);
    }
    return _detailsStream!;
  }

  final scaffoldKey = GlobalKey<ScaffoldState>();
  final Set<String> _expireCheckedOrderIds = {};
  int? _lastOrderStatus;
  bool _cancelInProgress = false;
  final Set<String> _ratingPrompts = {};
  bool _receiptShowing = false;
  bool _recoveringPassengerOrder = false;
  bool _leavingClosedPassengerOrder = false;
  final List<_PassengerAlertEvent> _pendingPassengerAlerts = [];
  DocumentReference? _screenOrderRef;
  DocumentReference? _lastVisiblePassengerOrderRef;
  OrderRecord? _lastVisiblePassengerOrder;
  String? _optimisticallyCancelledOrderPath;
  DateTime? _optimisticallyCancelledAt;

  bool _shouldIgnoreOrderRef(DocumentReference? ref) {
    if (FFAppState().shouldIgnorePassengerOrderRef(ref)) {
      return true;
    }
    final ignoredPath = _optimisticallyCancelledOrderPath;
    final ignoredAt = _optimisticallyCancelledAt;
    if (ref?.path == null || ignoredPath == null || ignoredAt == null) {
      return false;
    }
    if (ref!.path != ignoredPath) {
      return false;
    }
    return DateTime.now().difference(ignoredAt) < const Duration(seconds: 15);
  }

  DocumentReference? _explicitPassengerOrderRef() {
    final path = (widget.orderDocPath ?? '').trim();
    if (path.startsWith('order/') || path.startsWith('orders/')) {
      final explicitRef = BackendRefs.instance.doc(path);
      if (_shouldIgnoreOrderRef(explicitRef)) {
        return null;
      }
      return explicitRef;
    }
    return null;
  }

  DocumentReference? _effectivePassengerOrderRef() {
    final explicitRef = _explicitPassengerOrderRef();
    if (explicitRef != null) {
      return explicitRef;
    }
    final ref = getEffectivePassengerOrderRef(currentUserDocument);
    if (ref != null && !_shouldIgnoreOrderRef(ref)) {
      return ref;
    }
    // The create response can arrive before the user profile reflects it.
    final confirmedRef = getEffectivePassengerLegacyOrderRef();
    if (!_shouldIgnoreOrderRef(confirmedRef) &&
        FFAppState().shouldShowPassengerWaitingScreen(confirmedRef)) {
      return confirmedRef;
    }
    return null;
  }

  DocumentReference? _currentScreenOrderRef() {
    if (FFAppState().passengerOrderCreationInFlight &&
        _explicitPassengerOrderRef() == null &&
        _effectivePassengerOrderRef() == null) {
      return null;
    }
    return _screenOrderRef ??
        _effectivePassengerOrderRef() ??
        _lastVisiblePassengerOrderRef;
  }

  bool _canHoldCachedPassengerOrderDuringSync() {
    final cachedOrder = _lastVisiblePassengerOrder;
    if (cachedOrder == null) {
      return false;
    }
    final status = cachedOrder.status;
    return status >= 0 && status < 5;
  }

  bool _canHoldAssignedOrderDuringSync(OrderRecord order, int effectiveStatus) {
    return effectiveStatus > 0 && effectiveStatus < 5;
  }

  int _effectivePassengerOrderStatus(OrderRecord order) {
    final cancelledBy =
        (order.snapshotData['cancelledBy'] ?? '').toString().trim();
    final cancelStage =
        (order.snapshotData['cancelStage'] ?? '').toString().trim();
    final cancelledAt = order.snapshotData['cancelledAt'];
    if ((cancelledBy.isNotEmpty ||
            cancelStage.isNotEmpty ||
            cancelledAt != null) &&
        order.status < 5) {
      return 6;
    }
    final rawStatus = order.snapshotData['status'];
    final parsedStatus = rawStatus is int
        ? rawStatus
        : rawStatus is num
            ? rawStatus.toInt()
            : rawStatus is String
                ? int.tryParse(rawStatus)
                : null;
    final status = parsedStatus ?? order.status;
    if (status <= 0 && order.idDriver != null) {
      return 2;
    }
    if (status == 1) {
      return 2;
    }
    return status;
  }

  void _syncLocalPassengerOrderRef(DocumentReference? value) {
    if (value != null) {
      _screenOrderRef = value;
    }
    final local = getEffectivePassengerLegacyOrderRef();
    if (local?.path == value?.path) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          getEffectivePassengerLegacyOrderRef()?.path != local?.path) {
        return;
      }
      FFAppState().syncLegacyOrderRefs(
        passengerOrderRef: value,
        driverOrderRef: getEffectiveDriverLegacyOrderRef(),
      );
      FFAppState().update(() {});
    });
  }

  String _tr({
    required String ru,
    required String kk,
  }) {
    return FFLocalizations.of(context).getVariableText(
      ruText: ru,
      kkText: kk,
    );
  }

  Widget _buildOrderCreationError(String message) {
    final text = message.trim().isNotEmpty
        ? message.trim()
        : _tr(
            ru: 'Не удалось создать заказ. Проверьте интернет и попробуйте еще раз.',
            kk: 'Тапсырыс жасау мүмкін болмады. Интернетті тексеріп, қайталап көріңіз.',
          );
    void returnToForm() {
      FFAppState().clearPassengerOrderCreationState();
      context.goNamed(HomePageWidget.routeName);
    }

    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: MTaxiBrand(compact: true),
              ),
              const SizedBox(height: 12),
              MTaxiScreenHeading(
                icon: Icons.error_outline,
                section: _tr(ru: 'ПОЕЗДКА И ДОСТАВКА', kk: 'САПАР ЖӘНЕ ЖЕТКІЗУ'),
                title: _tr(ru: 'Заказ не создан', kk: 'Тапсырыс жасалмады'),
                description: text,
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: returnToForm,
                child: Text(_tr(ru: 'Повторить', kk: 'Қайталау')),
              ),
              OutlinedButton(
                onPressed: returnToForm,
                child: Text(_tr(ru: 'Назад к заказу', kk: 'Тапсырысқа қайту')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmPassengerCancellation(
    OrderRecord order, {
    bool assigned = false,
  }) async {
    if (_cancelInProgress) return;
    final confirmed = await showMTaxiConfirmation(
      context,
      icon: Icons.cancel_outlined,
      section: _tr(ru: 'ПОЕЗДКА В РАБОТЕ', kk: 'САПАР ОРЫНДАЛУДА'),
      title: _tr(
        ru: 'Отменить заказ?',
        kk: 'Тапсырысты болдырмау керек пе?',
      ),
      description: assigned
          ? _tr(
              ru: 'Отмена доступна до начала поездки. Деньги возвращаются после подтверждения отмены сервером.',
              kk: 'Сапар басталғанға дейін бас тартуға болады. Ақша сервер бас тартуды растағаннан кейін қайтарылады.',
            )
          : _tr(
              ru: 'Поиск водителя будет остановлен.',
              kk: 'Жүргізушіні іздеу тоқтатылады.',
            ),
      action: _tr(ru: 'Отменить заказ', kk: 'Тапсырысты болдырмау'),
      destructive: true,
    );
    if (confirmed && mounted) await _cancelPassengerOrderConfirmed(order);
  }

  void _recoverPassengerOrderOrReturnHome() {
    if (_recoveringPassengerOrder) return;
    _recoveringPassengerOrder = true;
    final orderPathAtStart = _currentScreenOrderRef()?.path;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      DocumentReference? recoveredOrderRef;
      for (var attempt = 0; attempt < 3; attempt++) {
        recoveredOrderRef = await recoverActivePassengerOrderRefFromServer();
        if (_shouldIgnoreOrderRef(recoveredOrderRef)) {
          recoveredOrderRef = null;
        }
        if (recoveredOrderRef != null || !mounted) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
      if (!mounted) return;
      _recoveringPassengerOrder = false;
      // Ignore a bootstrap response overtaken by a confirmed create response.
      if (_currentScreenOrderRef()?.path != orderPathAtStart) return;
      if (recoveredOrderRef != null) {
        _screenOrderRef = recoveredOrderRef;
        _lastVisiblePassengerOrderRef = recoveredOrderRef;
        FFAppState().allowPassengerWaitingScreen(recoveredOrderRef);
        FFAppState().syncLegacyOrderRefs(
          passengerOrderRef: recoveredOrderRef,
          driverOrderRef: getEffectiveDriverLegacyOrderRef(),
        );
        FFAppState().clearPassengerOrderCreationState();
        FFAppState().update(() {});
        return;
      }
      if (FFAppState().passengerOrderCreationInFlight) {
        FFAppState().update(() {});
        return;
      }
      _lastVisiblePassengerOrderRef = null;
      FFAppState().syncLegacyOrderRefs(
        passengerOrderRef: null,
        driverOrderRef: getEffectiveDriverLegacyOrderRef(),
      );
      FFAppState().clearPassengerOrderCreationState();
      FFAppState().update(() {});
      context.goNamed(HomePageWidget.routeName);
    });
  }

  void _exitClosedPassengerOrder({
    DocumentReference? orderRef,
  }) {
    if (_leavingClosedPassengerOrder) {
      return;
    }
    _leavingClosedPassengerOrder = true;
    FFAppState().markPassengerOrderCancelledLocally(
      orderRef ?? _currentScreenOrderRef(),
      duration: const Duration(minutes: 5),
    );
    _screenOrderRef = null;
    _lastVisiblePassengerOrderRef = null;
    _lastVisiblePassengerOrder = null;
    FFAppState().forcePassengerMode();
    UserModeResolver.setTransientRoleState('PASSENGER');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      FFAppState().syncLegacyOrderRefs(
        passengerOrderRef: null,
        driverOrderRef: null,
      );
      FFAppState().clearPassengerOrderCreationState();
      FFAppState().update(() {});
      context.goNamed(
        HomePageWidget.routeName,
        queryParameters: {
          'forcePassenger': '1',
        },
      );
    });
  }

  String _phoneDigitsForWhatsApp(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('8') && digits.length == 11) {
      return '7${digits.substring(1)}';
    }
    return digits;
  }

  Future<void> _callDriver(String value) async {
    final digits = _phoneDigitsForWhatsApp(value);
    if (digits.isEmpty) return;
    await launchUrl(Uri.parse('tel:+$digits'));
  }

  Future<void> _openDriverWhatsApp(String value) async {
    final digits = _phoneDigitsForWhatsApp(value);
    if (digits.isEmpty) return;
    await launchUrl(
      Uri.parse('https://wa.me/$digits'),
      mode: LaunchMode.externalApplication,
    );
  }

  String _orderComment(OrderRecord order) {
    return (order.snapshotData['comment'] ?? order.comment).toString().trim();
  }

  String _orderDeliveryItem(OrderRecord order) {
    return (order.snapshotData['deliveryItem'] ??
            order.snapshotData['delivery_item'] ??
            order.snapshotData['deliveryItemText'] ??
            order.snapshotData['whatDelivery'] ??
            order.snapshotData['what_deliver'] ??
            order.snapshotData['item'] ??
            '')
        .toString()
        .trim();
  }

  String _safeOrderAddress(String value, String fallback) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? fallback : trimmed;
  }

  Widget _buildOrderInfoCard(
    OrderRecord order, {
    String? statusText,
  }) {
    final searching = order.status == 0 && order.idDriver == null;
    return MTaxiCard(
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
          Text(statusText ?? _tr(ru: 'Ищем водителя', kk: 'Жүргізуші ізделуде'),
              style:
                  const TextStyle(fontSize: 27, fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          Text(
              _safeOrderAddress(order.ot,
                  _tr(ru: 'Адрес уточняется', kk: 'Мекенжай нақтылануда')),
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          MTaxiDestinationLine(_safeOrderAddress(order.kuda,
              _tr(ru: 'Адрес уточняется', kk: 'Мекенжай нақтылануда'))),
          const SizedBox(height: 18),
          Text(formatAppCurrency(order.price),
              style:
                  const TextStyle(fontSize: 31, fontWeight: FontWeight.w700)),
          Text(_tr(ru: 'Ваша цена', kk: 'Сіздің бағаңыз'),
              style: const TextStyle(fontSize: 12)),
          if (searching) ...[
            const SizedBox(height: 18),
            const LinearProgressIndicator(),
            const SizedBox(height: 10),
            Text(_tr(
                ru: 'Водители увидят ваш заказ и смогут предложить свою цену.',
                kk: 'Жүргізушілер тапсырысыңызды көріп, өз бағасын ұсына алады.'))
          ],
          if (_orderComment(order).isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_orderComment(order))
          ],
          if (_orderDeliveryItem(order).isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_orderDeliveryItem(order))
          ],
        ]));
  }

  Widget _buildPendingCreationPreviewCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF20362E) : const Color(0xFFFFFFFF);
    final surfaceAlt =
        isDark ? const Color(0xFF29463A) : const Color(0xFFE5EEE2);
    final textColor = isDark ? Colors.white : _mtaxiLightText;
    final mutedColor = isDark ? const Color(0xFFB5CBBF) : _mtaxiLightMuted;
    final borderColor =
        isDark ? const Color(0xFF365449) : const Color(0xFFD3DFD2);
    final orderType = FFAppState().serviceType.trim().isNotEmpty
        ? FFAppState().serviceType.trim()
        : (FFAppState().delivery ? 'delivery' : 'taxi');
    String orderTypeLabel;
    switch (orderType) {
      case 'delivery':
        orderTypeLabel = _tr(ru: 'Доставка', kk: 'Жеткізу');
        break;
      case 'intercity':
        orderTypeLabel = _tr(ru: 'Межгород', kk: 'Қалааралық');
        break;
      default:
        orderTypeLabel = _tr(ru: 'Такси', kk: 'Такси');
    }
    final from = _safeOrderAddress(
      FFAppState().otkkudaString,
      _tr(ru: 'не указано', kk: 'көрсетілмеген'),
    );
    final to = _safeOrderAddress(
      FFAppState().kudaString,
      _tr(ru: 'Адрес уточняется', kk: 'Мекенжай нақтылануда'),
    );
    final comment = FFAppState().comment.trim();
    final deliveryItem = FFAppState().deliveryItem.trim();
    final price = FFAppState().price.trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            blurRadius: 28,
            color: Colors.black.withValues(alpha: 0.14),
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.center,
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF4A5A60) : const Color(0xFFD8D3DC),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.center,
            child: Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: _mtaxiMint.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.search_rounded,
                color: _mtaxiMint,
                size: 30,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _tr(
              ru: 'Ищем водителя',
              kk: 'Жүргізуші ізделуде',
            ),
            textAlign: TextAlign.center,
            style: FlutterFlowTheme.of(context).titleLarge.override(
                  font: TextStyle(
                      fontFamily: 'Noto Sans', fontWeight: FontWeight.w700),
                  color: textColor,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            _tr(
              ru: 'Заказ создан. Водители уже видят его в ленте.',
              kk: 'Тапсырыс жасалды. Жүргізушілер оны қазірдің өзінде көреді.',
            ),
            textAlign: TextAlign.center,
            style: FlutterFlowTheme.of(context)
                .bodySmall
                .override(color: mutedColor),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: surfaceAlt,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_tr(ru: 'Откуда', kk: 'Қайдан')}: $from',
                  style: FlutterFlowTheme.of(context)
                      .bodyMedium
                      .override(color: mutedColor),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_tr(ru: 'Куда', kk: 'Қайда')}: $to',
                  style: FlutterFlowTheme.of(context)
                      .bodyMedium
                      .override(color: mutedColor),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        orderTypeLabel,
                        style: FlutterFlowTheme.of(context)
                            .bodySmall
                            .override(color: mutedColor),
                      ),
                    ),
                    if (price.isNotEmpty)
                      Text(
                        '$price ₸',
                        style: FlutterFlowTheme.of(context).bodyLarge.override(
                              font: TextStyle(
                                fontFamily: 'Noto Sans',
                                fontWeight: FontWeight.w700,
                              ),
                              color: isDark ? Colors.white : _mtaxiPlum,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (orderType == 'delivery' && deliveryItem.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '${_tr(ru: 'Что доставить', kk: 'Не жеткізу керек')}: $deliveryItem',
              style: FlutterFlowTheme.of(context)
                  .bodySmall
                  .override(color: mutedColor),
            ),
          ],
          if (orderType != 'delivery' && comment.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '${_tr(ru: 'Комментарий', kk: 'Пікір')}: $comment',
              style: FlutterFlowTheme.of(context)
                  .bodySmall
                  .override(color: mutedColor),
            ),
          ],
        ],
      ),
    );
  }

  String _orderDriverName(OrderRecord order, UsersRecord? driver) {
    final fromUser = buildDisplayNameFromData(
      driver?.snapshotData ?? const <String, dynamic>{},
      fallback: driver?.displayName ?? '',
    );
    if (fromUser.isNotEmpty) return fromUser;
    final fromOrder = normalizeDisplayText(order.snapshotData['driverName']);
    if (fromOrder.isNotEmpty) return fromOrder;
    return _tr(ru: 'Водитель', kk: 'Жүргізуші');
  }

  String _orderDriverPhone(OrderRecord order, UsersRecord? driver) {
    final fromUser = (driver?.phoneNumber ?? '').trim();
    if (fromUser.isNotEmpty) return fromUser;
    return (order.snapshotData['driverPhone'] ?? '').toString().trim();
  }

  String _activeOrderStatusText(int status) {
    switch (status) {
      case 0:
        return _tr(ru: 'Ищем водителя', kk: 'Жүргізуші ізделуде');
      case 1:
      case 2:
        return _tr(
            ru: 'Водитель принял заказ', kk: 'Жүргізуші тапсырысты қабылдады');
      case 3:
        return _tr(ru: 'Водитель прибыл', kk: 'Жүргізуші келді');
      case 4:
        return _tr(ru: 'Поездка началась', kk: 'Сапар басталды');
      case 5:
        return _tr(ru: 'Заказ завершен', kk: 'Тапсырыс аяқталды');
      case 6:
        return _tr(ru: 'Заказ отменен', kk: 'Тапсырыс болдырылмады');
      default:
        return _tr(ru: 'Статус обновляется', kk: 'Күй жаңартылуда');
    }
  }

  Future<void> _showPassengerClosureAlert(
    OrderRecord order, {
    String? overrideMessage,
  }) async {
    return _showPassengerClosureAlertByStatus(
      status: _effectivePassengerOrderStatus(order),
      orderRef: order.reference,
      overrideMessage: overrideMessage,
    );
  }

  Future<void> _showPassengerClosureAlertByStatus({
    required int status,
    required DocumentReference orderRef,
    String? overrideMessage,
  }) async {
    _pendingPassengerAlerts.clear();
    if (_receiptShowing) return;
    if (status == 5 && mounted && _ratingPrompts.add(orderRef.path)) {
      _receiptShowing = true;
      try {
        await showTripRating(context, orderRef.path);
      } finally {
        _receiptShowing = false;
      }
    }
    if (mounted) _exitClosedPassengerOrder(orderRef: orderRef);
  }

  String? _passengerStatusAlertMessage(int status) {
    switch (status) {
      case 1:
      case 2:
        return _tr(
          ru: 'Водитель принял заказ и едет к вам',
          kk: 'Жүргізуші тапсырысты қабылдап, сізге келе жатыр',
        );
      case 3:
        return _tr(
          ru: 'Водитель приехал',
          kk: 'Жүргізуші келді',
        );
      case 4:
        return _tr(
          ru: 'Поездка началась',
          kk: 'Сапар басталды',
        );
      default:
        return null;
    }
  }

  Future<void> _showPassengerStatusAlert(OrderRecord order) async {
    if (!mounted) {
      return;
    }
    final status = _effectivePassengerOrderStatus(order);
    if (!shouldAnnounceOrderStatusOnce(
      audience: 'passenger',
      orderRef: order.reference,
      status: status,
    )) {
      return;
    }
    final message = _passengerStatusAlertMessage(status);
    if (message == null || message.isEmpty) {
      return;
    }
    if (status == 3) {
      unawaited(_playDriverArrivedSound());
    }
    // The trip panel reflects this state; repeated foreground banners obscure it.
  }

  void _maybeNotifyOrderStatus(OrderRecord order) {
    final status = _effectivePassengerOrderStatus(order);
    if (_lastOrderStatus == status) {
      return;
    }
    _lastOrderStatus = status;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (status >= 5) {
        unawaited(_showPassengerClosureAlert(order));
        return;
      }
      unawaited(_showPassengerStatusAlert(order));
    });
  }

  Future<void> _playDriverArrivedSound() async {
    if (!FFAppState().soundEnabled) {
      return;
    }
    var customPlayed = false;
    try {
      final player = AudioPlayer();
      await player.play(AssetSource('audios/whatsapp_notification.mp3'));
      unawaited(player.onPlayerComplete.first.then((_) => player.dispose()));
      customPlayed = true;
    } catch (_) {}
    if (!customPlayed) {
      try {
        await SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
      try {
        await FlutterRingtonePlayer().playNotification();
      } catch (_) {}
    }
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  Future<bool> _cancelPassengerOrder(OrderRecord order) async {
    final response = await makeCloudCall(
        'cancelPassengerOrder', {'orderDocPath': order.reference.path});
    if (response['success'] == true) return true;
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(response['error']?.toString() ??
              'Не удалось отменить заказ. Проверьте связь.')));
    return false;
  }

  Future<void> _cancelPassengerOrderConfirmed(
    OrderRecord order, {
    bool restoreDraft = false,
  }) async {
    if (_cancelInProgress) {
      return;
    }
    if (mounted) {
      setState(() {
        _cancelInProgress = true;
      });
    } else {
      _cancelInProgress = true;
    }

    bool confirmed = false;
    try {
      confirmed = await _cancelPassengerOrder(order);
    } finally {
      if (mounted) setState(() => _cancelInProgress = false);
    }
    if (!confirmed || !mounted) return;

    _optimisticallyCancelledOrderPath = order.reference.path;
    _optimisticallyCancelledAt = DateTime.now();
    FFAppState().markPassengerOrderCancelledLocally(order.reference);
    FFAppState().forcePassengerMode();
    _lastVisiblePassengerOrderRef = null;
    _lastVisiblePassengerOrder = null;
    UserModeResolver.setTransientRoleState('PASSENGER');
    try {
      await makeCloudCall(
        'updateUserPreferences',
        {
          'userDocPath': currentUserDocument?.reference.path,
          'targetRoleState': 'PASSENGER',
        },
        timeout: const Duration(seconds: 8),
      );
    } catch (_) {}
    UserModeResolver.setTransientRoleState('PASSENGER');
    FFAppState().syncLegacyOrderRefs(
      passengerOrderRef: null,
      driverOrderRef: null,
    );
    if (restoreDraft) {
      FFAppState().otkkudaString = order.ot;
      FFAppState().kudaString = order.kuda;
      FFAppState().otkudaCoord = order.otCoords;
      FFAppState().kudaCoords = order.kudaCoords;
      FFAppState().comment = order.comment;
      FFAppState().deliveryItem = (order.snapshotData['deliveryItem'] ??
              order.snapshotData['delivery_item'] ??
              '')
          .toString();
      final orderType = (order.snapshotData['type'] as String?) ?? 'taxi';
      FFAppState().serviceType = orderType;
      if (orderType == 'delivery') {
        FFAppState().delivery = true;
        FFAppState().taxi = false;
      } else if (orderType == 'intercity') {
        FFAppState().delivery = false;
        FFAppState().taxi = false;
      } else {
        FFAppState().delivery = false;
        FFAppState().taxi = true;
      }
    } else {
      FFAppState().clearPassengerOrderCreationState();
    }
    FFAppState().update(() {});
    if (!mounted) {
      return;
    }
    context.goNamed(
      HomePageWidget.routeName,
      queryParameters: {
        'forcePassenger': '1',
      },
    );
  }

  Future<void> _restorePendingOrderDraftAndExit(
    OrderRecord order, {
    bool showSnack = false,
  }) async {
    _lastVisiblePassengerOrderRef = null;
    _lastVisiblePassengerOrder = null;
    if (showSnack && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Заказ отменен. Исполнитель не найден'),
          duration: Duration(seconds: 3),
        ),
      );
    }
    FFAppState().otkkudaString = order.ot;
    FFAppState().kudaString = order.kuda;
    FFAppState().otkudaCoord = order.otCoords;
    FFAppState().kudaCoords = order.kudaCoords;
    FFAppState().comment = order.comment;
    FFAppState().deliveryItem = (order.snapshotData['deliveryItem'] ??
            order.snapshotData['delivery_item'] ??
            '')
        .toString();
    final orderType = (order.snapshotData['type'] as String?) ?? 'taxi';
    FFAppState().serviceType = orderType;
    if (orderType == 'delivery') {
      FFAppState().delivery = true;
      FFAppState().taxi = false;
    } else if (orderType == 'intercity') {
      FFAppState().delivery = false;
      FFAppState().taxi = false;
    } else {
      FFAppState().delivery = false;
      FFAppState().taxi = true;
    }
    FFAppState().syncLegacyOrderRefs(
      passengerOrderRef: null,
      driverOrderRef: getEffectiveDriverLegacyOrderRef(),
    );
    FFAppState().update(() {});
    if (!mounted) return;
    context.goNamed(HomePageWidget.routeName);
  }

  Future<void> _maybeRequestPendingOrderExpiration(OrderRecord order) async {
    final orderId = order.reference.id;
    if (_expireCheckedOrderIds.contains(orderId)) {
      return;
    }
    _expireCheckedOrderIds.add(orderId);
    final response = await makeCloudCall('expirePendingOrderIfNeeded', {
      'orderDocPath': order.reference.path,
    });
    if (!mounted) return;
    final success = response['success'] == true;
    final status = int.tryParse(response['status']?.toString() ?? '');
    if (!success) {
      _expireCheckedOrderIds.remove(orderId);
      return;
    }
    if (response['expired'] == true || (status != null && status >= 6)) {
      await _restorePendingOrderDraftAndExit(order, showSnack: true);
    }
  }

  @override
  void initState() {
    super.initState();
    _model = createModel(context, () => SeachDriverModel());

    WidgetsBinding.instance.addPostFrameCallback((_) => safeSetState(() {}));
  }

  @override
  void dispose() {
    _model.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<FFAppState>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pageBg = isDark ? const Color(0xFF14261F) : const Color(0xFFF3F3E9);

    return GestureDetector(
      onTap: () {
        FocusScope.of(context).unfocus();
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        key: scaffoldKey,
        backgroundColor: pageBg,
        body: SafeArea(
          top: true,
          child: AuthUserStreamWidget(
            builder: (context) {
              final effectiveOrderRef = _effectivePassengerOrderRef();
              final hasExplicitOrderRef = _explicitPassengerOrderRef() != null;
              if (effectiveOrderRef != null) {
                FFAppState().allowPassengerWaitingScreen(effectiveOrderRef);
                FFAppState().clearIgnoredPassengerOrderRef(
                  effectiveOrderRef.path,
                );
                _lastVisiblePassengerOrderRef = effectiveOrderRef;
                _screenOrderRef = effectiveOrderRef;
              }
              final orderRef = _currentScreenOrderRef();
              _syncLocalPassengerOrderRef(orderRef);
              if (orderRef == null) {
                final cachedOrder = _lastVisiblePassengerOrder;
                final creationInFlight =
                    FFAppState().passengerOrderCreationInFlight;
                final creationError =
                    FFAppState().passengerOrderCreationError.trim();
                if (creationInFlight) {
                  _recoverPassengerOrderOrReturnHome();
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: _buildPendingCreationPreviewCard(),
                    ),
                  );
                }
                if (creationError.isNotEmpty) {
                  return _buildOrderCreationError(creationError);
                }
                if (_canHoldCachedPassengerOrderDuringSync() &&
                    cachedOrder != null) {
                  _recoverPassengerOrderOrReturnHome();
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: _buildOrderInfoCard(
                        cachedOrder,
                        statusText: _activeOrderStatusText(
                          _effectivePassengerOrderStatus(cachedOrder),
                        ),
                      ),
                    ),
                  );
                }
                _recoverPassengerOrderOrReturnHome();
                return Center(
                  child: SizedBox(
                    width: 50.0,
                    height: 50.0,
                    child: CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(
                        _mtaxiMint,
                      ),
                    ),
                  ),
                );
              }
              return StreamBuilder<OrderRecord>(
                key: ValueKey(orderRef.path),
                stream: _streamForOrder(orderRef.path),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    final cachedOrder = _lastVisiblePassengerOrder;
                    if (cachedOrder != null &&
                        cachedOrder.reference.path == orderRef.path &&
                        _canHoldCachedPassengerOrderDuringSync()) {
                      _recoverPassengerOrderOrReturnHome();
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: _buildOrderInfoCard(
                            cachedOrder,
                            statusText: _activeOrderStatusText(
                              _effectivePassengerOrderStatus(cachedOrder),
                            ),
                          ),
                        ),
                      );
                    }
                    _recoverPassengerOrderOrReturnHome();
                    return Center(
                      child: SizedBox(
                        width: 50.0,
                        height: 50.0,
                        child: CircularProgressIndicator(
                          valueColor: AlwaysStoppedAnimation<Color>(
                            _mtaxiMint,
                          ),
                        ),
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    final cachedOrder = _lastVisiblePassengerOrder;
                    if (cachedOrder != null &&
                        cachedOrder.reference.path == orderRef.path) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: _buildOrderInfoCard(
                            cachedOrder,
                            statusText: _activeOrderStatusText(
                              _effectivePassengerOrderStatus(cachedOrder),
                            ),
                          ),
                        ),
                      );
                    }
                    return Center(
                      child: SizedBox(
                        width: 50.0,
                        height: 50.0,
                        child: CircularProgressIndicator(
                          valueColor: AlwaysStoppedAnimation<Color>(
                            _mtaxiMint,
                          ),
                        ),
                      ),
                    );
                  }

                  final order = snapshot.data!;
                  _screenOrderRef = order.reference;
                  final cachedOrderForSameRef =
                      _lastVisiblePassengerOrder?.reference.path ==
                              order.reference.path
                          ? _lastVisiblePassengerOrder
                          : null;
                  final currentEffectiveStatus =
                      _effectivePassengerOrderStatus(order);
                  final cachedEffectiveStatus = cachedOrderForSameRef == null
                      ? null
                      : _effectivePassengerOrderStatus(cachedOrderForSameRef);
                  final shouldHoldAssignedDriverSnapshot =
                      order.idDriver == null &&
                          cachedOrderForSameRef?.idDriver != null &&
                          _canHoldAssignedOrderDuringSync(
                            cachedOrderForSameRef!,
                            _effectivePassengerOrderStatus(
                              cachedOrderForSameRef,
                            ),
                          );
                  final shouldHoldStatusRegression =
                      cachedOrderForSameRef != null &&
                          cachedEffectiveStatus != null &&
                          currentEffectiveStatus < cachedEffectiveStatus &&
                          _canHoldAssignedOrderDuringSync(
                            cachedOrderForSameRef,
                            cachedEffectiveStatus,
                          );
                  final visibleOrder = shouldHoldAssignedDriverSnapshot ||
                          shouldHoldStatusRegression
                      ? cachedOrderForSameRef
                      : order;
                  _lastVisiblePassengerOrderRef = order.reference;
                  _lastVisiblePassengerOrder = visibleOrder;
                  if (FFAppState().passengerOrderCreationInFlight ||
                      FFAppState().passengerOrderCreationError.isNotEmpty) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      FFAppState().clearPassengerOrderCreationState();
                    });
                  }
                  final effectiveStatus =
                      _effectivePassengerOrderStatus(visibleOrder);
                  _maybeNotifyOrderStatus(visibleOrder);

                  if (effectiveStatus == 0 &&
                      order.idDriver == null &&
                      !hasExplicitOrderRef &&
                      !FFAppState().shouldShowPassengerWaitingScreen(
                        order.reference,
                      )) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      context.goNamed(HomePageWidget.routeName);
                    });
                    return const SizedBox.shrink();
                  }

                  if (effectiveStatus == 0 && order.idDriver == null) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      unawaited(_maybeRequestPendingOrderExpiration(order));
                    });
                  }

                  if (effectiveStatus >= 5) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted) return;
                      unawaited(_showPassengerClosureAlert(order));
                    });
                    return Center(
                      child: SizedBox(
                        width: 50.0,
                        height: 50.0,
                        child: CircularProgressIndicator(
                          valueColor: AlwaysStoppedAnimation<Color>(
                            _mtaxiMint,
                          ),
                        ),
                      ),
                    );
                  }

                  if (visibleOrder.idDriver == null) {
                    if (_canHoldAssignedOrderDuringSync(
                        order, effectiveStatus)) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        unawaited(
                          Future<void>.delayed(
                            const Duration(milliseconds: 250),
                            () async {
                              if (!mounted) return;
                              final recoveredOrderRef =
                                  await recoverActivePassengerOrderRefFromServer();
                              if (!mounted || recoveredOrderRef == null) {
                                return;
                              }
                              _lastVisiblePassengerOrderRef = recoveredOrderRef;
                              FFAppState().syncLegacyOrderRefs(
                                passengerOrderRef: recoveredOrderRef,
                                driverOrderRef:
                                    getEffectiveDriverLegacyOrderRef(),
                              );
                              FFAppState().update(() {});
                            },
                          ),
                        );
                      });
                    }
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                      children: [
                        _buildOrderInfoCard(
                                      visibleOrder,
                                      statusText: _tr(
                                        ru: _canHoldAssignedOrderDuringSync(
                                          order,
                                          effectiveStatus,
                                        )
                                            ? 'Водитель назначается...'
                                            : 'Идет поиск водителя',
                                        kk: _canHoldAssignedOrderDuringSync(
                                          order,
                                          effectiveStatus,
                                        )
                                            ? 'Жүргізуші тағайындалуда...'
                                            : 'Жүргізуші ізделуде',
                                      ),
                                    ),
                        const SizedBox(height: 8),
                        PassengerOffers(
                          passengerPrice: visibleOrder.price,
                          orderDocPath: visibleOrder.reference.path,
                        ),
                        const SizedBox(height: 8),
                        FFButtonWidget(
                            onPressed: _cancelInProgress
                                ? null
                                : () => _confirmPassengerCancellation(
                                      visibleOrder,
                                    ),
                            text: _cancelInProgress
                                ? _tr(
                                    ru: 'Отменяем...',
                                    kk: 'Болдырылуда...',
                                  )
                                : _tr(
                                    ru: 'Отменить заказ',
                                    kk: 'Тапсырысты болдырмау',
                                  ),
                            options: FFButtonOptions(
                              height: 52.0,
                              color: MTaxiDesign.card(context),
                              textStyle: FlutterFlowTheme.of(context)
                                  .titleSmall
                                  .override(
                                    color: Theme.of(context).colorScheme.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                              borderSide: BorderSide(
                                color: Theme.of(context).dividerColor,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                          ),
                        if (visibleOrder.otCoords != null) ...[
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: SizedBox(height: 190, child: OrderPreview(
                              mapOnly: true,
                              order: {
                                ...visibleOrder.snapshotData,
                                'fromPoint': visibleOrder.otCoords == null
                                    ? null
                                    : {
                                        'lat': visibleOrder.otCoords!.latitude,
                                        'lng': visibleOrder.otCoords!.longitude
                                      },
                                'toPoint': visibleOrder.kudaCoords == null
                                    ? null
                                    : {
                                        'lat':
                                            visibleOrder.kudaCoords!.latitude,
                                        'lng':
                                            visibleOrder.kudaCoords!.longitude
                                      }
                              },
                              onAccept: () {},
                              onOffer: () {})),
                          ),
                        ],
                      ],
                    );
                  }

                  final driverName = _orderDriverName(visibleOrder, null);
                  final driverPhone = _orderDriverPhone(visibleOrder, null);
                  final driverCar =
                      (visibleOrder.snapshotData['driverCar'] ?? '')
                          .toString()
                          .trim();
                  final driverPlate =
                      (visibleOrder.snapshotData['driverPlate'] ?? '')
                          .toString()
                          .trim();

                  final tripTitle = switch (effectiveStatus) {
                    3 => _tr(ru: 'Водитель на месте', kk: 'Жүргізуші орнында'),
                    4 => _tr(ru: 'Вы в пути', kk: 'Сіз жолдасыз'),
                    _ => _tr(ru: 'Водитель едет к вам', kk: 'Жүргізуші сізге келе жатыр'),
                  };
                  final tripSubtitle = switch (effectiveStatus) {
                    3 => _tr(ru: 'Можно выходить к машине.', kk: 'Көлікке шығуға болады.'),
                    4 => _tr(ru: 'Поездка началась.', kk: 'Сапар басталды.'),
                    _ => _tr(ru: 'Заказ принят', kk: 'Тапсырыс қабылданды'),
                  };
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        decoration: const BoxDecoration(gradient: LinearGradient(
                          colors: [MTaxiDesign.ink, MTaxiDesign.forest])),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(_tr(ru: 'ЗАКАЗ В РАБОТЕ', kk: 'БЕЛСЕНДІ ТАПСЫРЫС'),
                            style: const TextStyle(color: MTaxiDesign.gold, fontSize: 10,
                              letterSpacing: 1, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(tripTitle, style: const TextStyle(color: MTaxiDesign.paper,
                            fontWeight: FontWeight.w700, fontSize: 29)),
                          const SizedBox(height: 4),
                          Text(tripSubtitle, style: const TextStyle(color: MTaxiDesign.pale)),
                        ]),
                      ),
                      Expanded(
                        child: TripNavigation(
                            orderDocPath: visibleOrder.reference.path,
                            isDriver: false),
                      ),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * 0.47,
                        ),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                              child: TripPanel(
                                order: {
                                  ...visibleOrder.snapshotData,
                                  'ot': visibleOrder.ot,
                                  'kuda': visibleOrder.kuda,
                                  'price': visibleOrder.price,
                                  'driverName': driverName,
                                  'driverCar': driverCar,
                                  'driverPlate': driverPlate
                                },
                                status: effectiveStatus,
                                driver: false,
                                showHeading: false,
                                busy: _cancelInProgress,
                                contacts:
                                    Wrap(spacing: 8, runSpacing: 8, children: [
                                  OutlinedButton.icon(
                                      onPressed: driverPhone.isEmpty
                                          ? null
                                          : () => _callDriver(driverPhone),
                                      icon: const Icon(Icons.call_outlined),
                                      label: Text(_tr(
                                          ru: 'Позвонить',
                                          kk: 'Қоңырау шалу'))),
                                  OutlinedButton.icon(
                                      onPressed: driverPhone.isEmpty
                                          ? null
                                          : () =>
                                              _openDriverWhatsApp(driverPhone),
                                      icon:
                                          const Icon(Icons.chat_bubble_outline),
                                      label: const Text('WhatsApp')),
                                  OutlinedButton.icon(
                                      onPressed: () => openTripChat(
                                          context, visibleOrder.reference.path),
                                      icon: const Icon(Icons.forum_outlined),
                                      label: const Text('Чат')),
                                ]),
                                onCancel: effectiveStatus == 2 ||
                                        effectiveStatus == 3
                                    ? () => _confirmPassengerCancellation(
                                          order,
                                          assigned: true,
                                        )
                                    : null,
                              ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
