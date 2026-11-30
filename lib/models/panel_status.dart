import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Статус детали кузова на схеме. Совпадает с классами
/// .panel.none/.progress/.done/.defect в HTML-макете.
///
/// Совпадает с App\Enums\PanelStatus на бекенде: status выводится из
/// condition (см. PanelCondition) или отметки «не проверено», не хранится.
enum PanelStatus { none, inProgress, done, defect, notChecked }

extension PanelStatusX on PanelStatus {
  Color color(AppColors c) => switch (this) {
    PanelStatus.none => c.statusNone,
    PanelStatus.inProgress => c.statusProgress,
    PanelStatus.done => c.statusDone,
    PanelStatus.defect => c.statusDefect,
    // приглушённый, но отличимый от «не начато»: пункт закрыт без оценки
    PanelStatus.notChecked => c.text3,
  };

  String get label => switch (this) {
    PanelStatus.none => 'Не начато',
    PanelStatus.inProgress => 'В работе',
    PanelStatus.done => 'Готово',
    PanelStatus.defect => 'Дефект',
    PanelStatus.notChecked => 'Не проверено',
  };
}

/// Разбор значения поля `status` из ответа Laravel API
/// (App\Enums\PanelStatus, snake_case-строки).
PanelStatus panelStatusFromApi(String value) => switch (value) {
  'in_progress' => PanelStatus.inProgress,
  'done' => PanelStatus.done,
  'defect' => PanelStatus.defect,
  'not_checked' => PanelStatus.notChecked,
  _ => PanelStatus.none,
};
