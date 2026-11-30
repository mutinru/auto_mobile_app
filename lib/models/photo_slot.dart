/// Ракурс фото общего вида машины: по одному снимку на ракурс, новый
/// заменяет прежний. Дополнительные фото общего вида — без ракурса.
/// Совпадает с App\Enums\PhotoSlot на бекенде.
enum PhotoSlot {
  front('front', 'Спереди'),
  rear('rear', 'Сзади'),
  left('left', 'Слева'),
  right('right', 'Справа');

  const PhotoSlot(this.apiValue, this.label);

  final String apiValue;
  final String label;

  /// Незнакомый ракурс (сервер новее приложения) — как дополнительное фото.
  static PhotoSlot? fromApi(String? value) {
    for (final slot in PhotoSlot.values) {
      if (slot.apiValue == value) return slot;
    }
    return null;
  }
}

/// Кадры, где обычно виден госномер: передний и задний бампер, общий вид
/// спереди и сзади. После такого снимка сразу открывается «Номер на фото», и
/// снимок не уходит, пока исполнитель не нажмёт «Закрасить и загрузить».
/// На остальных экран открывается, только если номер нашёл ML Kit
/// (`addInspectionPhoto`).
bool expectsPlate({String? panelId, PhotoSlot? slot}) =>
    panelId == 'front_bumper' ||
    panelId == 'rear_bumper' ||
    slot == PhotoSlot.front ||
    slot == PhotoSlot.rear;
