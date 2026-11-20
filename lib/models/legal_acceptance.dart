/// Принята ли текущая редакция документов (`legal` в GET /me). Правило
/// считает сервер (`User::legalAcceptance()`): здесь редакции не
/// сравниваются, решает только [needsAcceptance].
class LegalAcceptance {
  const LegalAcceptance({
    this.acceptedVersion,
    required this.currentVersion,
    required this.needsAcceptance,
  });

  /// Код ошибки 428 «редакция не принята» — зеркало
  /// `RequireLegalConsent::CODE` на бекенде. По нему [ApiClient] открывает
  /// экран «Условия изменились».
  static const requiredCode = 'legal_consent_required';

  /// Последняя принятая редакция; null — не принимал ни одной.
  final String? acceptedVersion;

  /// Редакция на сервере — «2026-11-20» или «2026-11-18 18:00».
  final String currentVersion;

  /// Пока true — экран «Условия изменились», мутации сервер не пускает.
  final bool needsAcceptance;

  factory LegalAcceptance.fromJson(Map<String, dynamic> json) =>
      LegalAcceptance(
        acceptedVersion: json['accepted_version'] as String?,
        currentVersion: json['current_version'] as String? ?? '',
        needsAcceptance: json['needs_acceptance'] as bool? ?? false,
      );
}
