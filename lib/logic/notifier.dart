import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../core/format.dart';

/// Avisos no celular (Android e iPhone), fora do app.
///
/// Tudo é local: nada sai do aparelho. A notificação fica na barra até o usuário vê-la,
/// e tocar nela abre o histórico do produto.
class PriceNotifier {
  PriceNotifier._();
  static final PriceNotifier instance = PriceNotifier._();

  static const String _channelId = 'price_alerts';
  static const String _channelName = 'Alertas de preço';
  static const String _channelDescription =
      'Avisa quando o preço de um produto que você compra sobe ou cai.';
  static const String _payloadPrefix = 'product:';

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Chamado quando o usuário toca em uma notificação de produto.
  void Function(int productId)? onOpenProduct;

  Future<void> init() async {
    if (_ready) return;
    const android = AndroidInitializationSettings('@drawable/ic_stat_notify');
    // No iPhone a permissão só é pedida quando o app chamar requestPermission().
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: _onResponse,
    );
    _ready = true;
  }

  void _onResponse(NotificationResponse response) {
    final id = _productIdFrom(response.payload);
    if (id != null) onOpenProduct?.call(id);
  }

  int? _productIdFrom(String? payload) {
    if (payload == null || !payload.startsWith(_payloadPrefix)) return null;
    return int.tryParse(payload.substring(_payloadPrefix.length));
  }

  /// Produto da notificação que abriu o app (app fechado), se foi o caso.
  Future<int?> launchProductId() async {
    await init();
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    return _productIdFrom(details.notificationResponse?.payload);
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();

  /// Pede a permissão de notificações (Android 13+ e iPhone). Devolve se está liberada.
  Future<bool> requestPermission() async {
    await init();
    final iosGranted = await _ios?.requestPermissions(alert: true, badge: true, sound: true);
    if (iosGranted != null) return iosGranted;
    final granted = await _android?.requestNotificationsPermission();
    return granted ?? false;
  }

  /// A permissão está liberada agora?
  Future<bool> isEnabled() async {
    await init();
    final ios = _ios;
    if (ios != null) {
      final options = await ios.checkPermissions();
      return options?.isEnabled ?? false;
    }
    final enabled = await _android?.areNotificationsEnabled();
    return enabled ?? false;
  }

  NotificationDetails _details(String body) => NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDescription,
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBanner: true,
          presentList: true,
          presentSound: true,
        ),
      );

  /// Notificação de teste, para o usuário conferir se os avisos chegam.
  Future<void> showTest() async {
    await init();
    const body = 'Está tudo certo: você será avisado aqui quando o preço de um produto mudar.';
    await _plugin.show(0, 'Me Lembra Aí', body, _details(body));
  }

  /// Avisa que o custo de um produto mudou. [pct] > 0 = subiu.
  Future<void> showPriceChange({
    required int productId,
    required String productName,
    String? supplierName,
    required double oldCost,
    required double newCost,
    required double pct,
    bool supplierChanged = false,
  }) async {
    await init();
    final up = pct > 0;
    final title = up ? 'Preço subiu: $productName' : 'Preço caiu: $productName';

    final body = StringBuffer(
      '${money.format(oldCost)} → ${money.format(newCost)} (${formatPercent(pct)})',
    );
    if (supplierName != null) {
      body.write(supplierChanged ? ' agora em $supplierName' : ' em $supplierName');
    }
    body.write('.');
    final text = body.toString();
    await _plugin.show(
      productId,
      title,
      text,
      _details(text),
      payload: '$_payloadPrefix$productId',
    );
  }
}
