import '/trips/order_offers.dart' show driverOfferIncrements;
import '/design/mtaxi_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '/backend/backend_calls/backend_calls.dart';
import '/flutter_flow/internationalization.dart';
import 'map_attribution.dart';
import 'mtaxi_theme.dart';

class OrderPreview extends StatefulWidget {
  const OrderPreview(
      {super.key,
      required this.order,
      required this.onAccept,
      required this.onOffer,
      this.onOfferPrice,
      this.unavailable = false,
      this.busy = false,
      this.mapOnly = false});
  final Map<String, dynamic> order;
  final VoidCallback onAccept, onOffer;
  final ValueChanged<int>? onOfferPrice;
  final bool unavailable, busy, mapOnly;
  @override
  State<OrderPreview> createState() => _OrderPreviewState();
}

class _OrderPreviewState extends State<OrderPreview> {
  final _map = MapController();
  List<LatLng> _route = [];
  bool _ready = false;
  String? _routeMessage;
  LatLng? _point(dynamic value) => value is Map &&
          value['lat'] is num &&
          value['lng'] is num
      ? LatLng(
          (value['lat'] as num).toDouble(), (value['lng'] as num).toDouble())
      : null;
  @override
  void initState() {
    super.initState();
    _loadRoute();
  }

  Future<void> _loadRoute() async {
    final from = _point(widget.order['fromPoint']),
        to = _point(widget.order['toPoint']);
    if (from == null || to == null) return;
    final result = await makeCloudCall('routeLookup', {
      'from': {'lat': from.latitude, 'lng': from.longitude},
      'to': {'lat': to.latitude, 'lng': to.longitude}
    });
    if (!mounted) return;
    setState(() {
      _route = (result['coordinates'] as List? ?? [])
          .whereType<List>()
          .where((e) => e.length >= 2 && e[0] is num && e[1] is num)
          .map(
              (e) => LatLng((e[1] as num).toDouble(), (e[0] as num).toDouble()))
          .toList();
      if (result['success'] != true || _route.length < 2)
        _routeMessage = 'Маршрут временно недоступен';
    });
    if (_ready && _route.length > 1)
      _map.fitCamera(CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(_route),
          maxZoom: 17,
          padding: const EdgeInsets.all(30)));
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String tr(String ru, String kk) =>
        FFLocalizations.of(context).getVariableText(ruText: ru, kkText: kk);
    final from = _point(widget.order['fromPoint']),
        to = _point(widget.order['toPoint']);
    if (widget.mapOnly) {
      if (from == null) return const SizedBox.shrink();
      return FlutterMap(
          mapController: _map,
          options: MapOptions(
              initialCenter: from,
              initialZoom: 14,
              maxZoom: 18,
              onMapReady: () {
                _ready = true;
              }),
          children: [
            TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.mtaxi.app'),
            if (_route.length > 1)
              PolylineLayer(polylines: [
                Polyline(
                    points: _route, color: MTaxiDesign.teal, strokeWidth: 5)
              ]),
            MarkerLayer(markers: [
              Marker(
                  point: from,
                  width: 40,
                  height: 40,
                  child: const Icon(Icons.location_on,
                      color: MTaxiDesign.ink, size: 36)),
              if (to != null)
                Marker(
                    point: to,
                    width: 40,
                    height: 40,
                    child: const Icon(Icons.flag,
                        color: MTaxiDesign.teal, size: 32))
            ]),
            const MTaxiMapAttribution(),
          ]);
    }
    return SafeArea(
        top: false,
        child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(tr('Детали заказа', 'Тапсырыс мәліметтері'),
                            style: const TextStyle(
                                fontSize: 22, fontWeight: FontWeight.w700))),
                    IconButton(
                        tooltip: tr('Закрыть', 'Жабу'),
                        onPressed:
                            widget.busy ? null : () => Navigator.pop(context),
                        icon: const Icon(Icons.close))
                  ]),
                  const SizedBox(height: 8),
                  MTaxiCard(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    child: Column(children: [
                      _addressRow(context, widget.order['ot'],
                          tr('Откуда', 'Қайдан'), false),
                      const Divider(height: 1),
                      _addressRow(context, widget.order['kuda'],
                          tr('Куда', 'Қайда'), true),
                    ]),
                  ),
                  for (final field in {
                    'deliveryItem': tr('Что доставить', 'Не жеткізу керек'),
                    'comment': tr('Комментарий', 'Түсініктеме'),
                  }.entries)
                    if ((widget.order[field.key] ?? '')
                        .toString()
                        .trim()
                        .isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: MTaxiCard(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          child: Row(children: [
                            MTaxiIcon(
                                field.key == 'comment' ? 'chat' : 'parcel',
                                size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(field.value,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  Text(widget.order[field.key].toString()),
                                ])),
                          ]),
                        ),
                      ),
                  const SizedBox(height: 6),
                  MTaxiCard(
                    color: MTaxiDesign.selected(context),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Row(children: [
                      Expanded(
                          child: Text(tr('Цена пассажира', 'Жолаушы бағасы'))),
                      Text('${widget.order['price'] ?? '—'} ₸',
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  if (!widget.unavailable) ...[
                    FilledButton(
                        style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(44)),
                        onPressed: widget.busy ? null : widget.onAccept,
                        child: Text(widget.busy
                            ? tr('Подтверждаем…', 'Расталуда…')
                            : tr('Принять цену пассажира',
                                'Жолаушы бағасын қабылдау'))),
                    const SizedBox(height: 10),
                    Row(children: [
                      for (final increment in driverOfferIncrements(
                          (widget.order['price'] as num? ?? 500).round()))
                        Expanded(
                            child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 3),
                                child: OutlinedButton(
                                    key: ValueKey(
                                        'driver-offer-plus-$increment'),
                                    style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 2),
                                        minimumSize: const Size(0, 44)),
                                    onPressed: widget.busy
                                        ? null
                                        : () => widget.onOfferPrice != null
                                            ? widget.onOfferPrice!(
                                                (widget.order['price'] as num? ?? 500).round() +
                                                    increment)
                                            : widget.onOffer(),
                                    child: FittedBox(child: Text('+$increment ₸'))))),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                        tr('Предложение отправится сразу. Дождитесь ответа пассажира.',
                            'Ұсыныс бірден жіберіледі. Жолаушының жауабын күтіңіз.'),
                        style: const TextStyle(fontSize: 12)),
                  ] else
                    Text(tr('Заказ больше недоступен',
                        'Тапсырыс енді қолжетімсіз')),
                  const SizedBox(height: 14),
                  if (from != null)
                    ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                            height: 160,
                            child: FlutterMap(
                                mapController: _map,
                                options: MapOptions(
                                    initialCenter: from,
                                    initialZoom: 13,
                                    maxZoom: 18,
                                    onMapReady: () {
                                      _ready = true;
                                      if (_route.length > 1)
                                        _map.fitCamera(CameraFit.bounds(
                                            bounds:
                                                LatLngBounds.fromPoints(_route),
                                            maxZoom: 17,
                                            padding: const EdgeInsets.all(30)));
                                    }),
                                children: [
                                  TileLayer(
                                      urlTemplate:
                                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                      userAgentPackageName: 'com.mtaxi.app'),
                                  if (_route.length > 1)
                                    PolylineLayer(polylines: [
                                      Polyline(
                                          points: _route,
                                          color: MTaxiDesign.teal,
                                          strokeWidth: 4)
                                    ]),
                                  MarkerLayer(markers: [
                                    Marker(
                                        point: from,
                                        width: 36,
                                        height: 36,
                                        child: const Icon(Icons.location_on,
                                            color: MTaxiDesign.ink, size: 32)),
                                    if (to != null)
                                      Marker(
                                          point: to,
                                          width: 36,
                                          height: 36,
                                          child: const Icon(Icons.location_on,
                                              color: MTaxiDesign.teal,
                                              size: 32))
                                  ]),
                                  const MTaxiMapAttribution(),
                                ]))),
                  if (_routeMessage != null)
                    Text(tr('Маршрут временно недоступен',
                        'Бағыт уақытша қолжетімсіз')),
                ])));
  }

  Widget _addressRow(
      BuildContext context, Object? address, String label, bool end) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Icon(end ? Icons.circle : Icons.radio_button_unchecked,
            size: 12, color: scheme.primary),
        const SizedBox(width: 10),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(address?.toString() ?? '—',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(label,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11)),
        ])),
      ]),
    );
  }
}
