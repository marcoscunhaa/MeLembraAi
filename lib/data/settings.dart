/// Preferências do usuário. Ficam na tabela app_settings, então entram no backup.
class AppSettings {
  /// Avisa no celular quando o preço de uma compra sobe.
  final bool notifyOnIncrease;

  /// Avisa também quando o preço cai.
  final bool notifyOnDrop;

  /// Variação mínima (em %) para disparar o aviso.
  final double minChangePct;

  /// Já perguntamos se o usuário quer receber avisos no celular.
  final bool notificationsAsked;

  const AppSettings({
    this.notifyOnIncrease = true,
    this.notifyOnDrop = false,
    this.minChangePct = 1,
    this.notificationsAsked = false,
  });

  AppSettings copyWith({
    bool? notifyOnIncrease,
    bool? notifyOnDrop,
    double? minChangePct,
    bool? notificationsAsked,
  }) =>
      AppSettings(
        notifyOnIncrease: notifyOnIncrease ?? this.notifyOnIncrease,
        notifyOnDrop: notifyOnDrop ?? this.notifyOnDrop,
        minChangePct: minChangePct ?? this.minChangePct,
        notificationsAsked: notificationsAsked ?? this.notificationsAsked,
      );

  factory AppSettings.fromMap(Map<String, String> m) {
    const defaults = AppSettings();
    bool flag(String key, bool fallback) {
      final v = m[key];
      return v == null ? fallback : v == '1';
    }

    double number(String key, double fallback) {
      final v = double.tryParse(m[key] ?? '');
      return v ?? fallback;
    }

    return AppSettings(
      notifyOnIncrease: flag('notify_increase', defaults.notifyOnIncrease),
      notifyOnDrop: flag('notify_drop', defaults.notifyOnDrop),
      minChangePct: number('min_change_pct', defaults.minChangePct),
      notificationsAsked: flag('notifications_asked', defaults.notificationsAsked),
    );
  }

  Map<String, String> toMap() => {
        'notify_increase': notifyOnIncrease ? '1' : '0',
        'notify_drop': notifyOnDrop ? '1' : '0',
        'min_change_pct': minChangePct.toString(),
        'notifications_asked': notificationsAsked ? '1' : '0',
      };
}
