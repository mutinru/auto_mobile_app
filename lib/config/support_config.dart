/// Контакты поддержки.
///
/// Телефона нет намеренно: поддержка — чат и Telegram (QA №25). Ник —
/// канал t.me/bitnebitapp; на бекенде тот же — SUPPORT_TELEGRAM.
/// Чат в приложении — только для вошедших (SupportChatScreen),
/// гостя пункт «Написать в чат» ведёт в этот же Telegram.
class SupportConfig {
  SupportConfig._();

  /// Ник без @ — для https://t.me/<ник>.
  static const telegram = 'bitnebitapp';

  static Uri get telegramUri => Uri.https('t.me', '/$telegram');
}
