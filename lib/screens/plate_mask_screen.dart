import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../data/plate_tools.dart';
import '../models/inspection_panel.dart';
import '../state/inspection_store.dart';
import '../theme/app_colors.dart';
import '../widgets/app_ui.dart';

/// Экран «Номер на фото» для черновика снимка: номер не проверен, снимок
/// ждёт здесь «Закрасить и загрузить». Закрыли без загрузки — черновик
/// остаётся с теми же рамками, его можно открыть снова.
Future<void> openPlateCheck(
  BuildContext context,
  InspectionStore store,
  String clientId, {
  required String title,
}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) =>
        PlateMaskScreen(store: store, title: title, draftClientId: clientId),
  ),
);

/// «Скрыть номер» у снимка, который уже не черновик: в очереди или на
/// сервере. Закрашенный снимок заменит его.
Future<void> openPlateMask(
  BuildContext context,
  InspectionStore store, {
  required String? panelId,
  required PanelPhoto photo,
  required String title,
}) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: (_) => PlateMaskScreen(
      store: store,
      title: title,
      panelId: panelId,
      photo: photo,
    ),
  ),
);

/// Номер на снимке находит ML Kit (рамки уже закрашены), исполнитель
/// двигает и растягивает их, добавляет или убирает. «Номера в кадре нет»
/// только снимает рамки (их можно вернуть) — отправляет снимок отдельная
/// кнопка «Закрасить и загрузить». Закрашивается сжатая копия, она же уходит на сервер:
/// снимок с номером с телефона не уходит.
class PlateMaskScreen extends StatefulWidget {
  const PlateMaskScreen({
    super.key,
    required this.store,
    required this.title,
    this.draftClientId,
    this.panelId,
    this.photo,
  }) : assert((draftClientId == null) != (photo == null));

  final InspectionStore store;

  /// Что снято: «Передний бампер», «Общий вид · спереди».
  final String title;

  /// Черновик в очереди осмотра.
  final String? draftClientId;

  /// Готовый снимок (в очереди или на сервере) и его пункт (null — общий вид).
  final String? panelId;
  final PanelPhoto? photo;

  @override
  State<PlateMaskScreen> createState() => _PlateMaskScreenState();
}

class _PlateMaskScreenState extends State<PlateMaskScreen> {
  /// Сжатая копия: её размечаем и закрашиваем.
  String? _copy;

  /// Скачанный с сервера снимок — удалить после.
  String? _downloaded;
  Size _size = const Size(4, 3);
  List<Rect> _boxes = [];

  /// Рамки до «Номера в кадре нет» — вернутся, если передумать.
  List<Rect> _stashed = [];
  bool _noPlate = false;
  int? _selected;
  int _found = 0;
  bool _loading = true;
  bool _saving = false;
  bool _done = false;
  String? _error;

  bool get _isDraft => widget.draftClientId != null;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var initial = const <Rect>[];
      String path;
      var prepared = false;
      if (_isDraft) {
        final op = widget.store.queuedPhoto(widget.draftClientId!);
        if (op == null) {
          // снимок уже ушёл или удалён — проверять нечего
          if (mounted) Navigator.of(context).pop();
          return;
        }
        path = op.path;
        prepared = op.prepared;
        initial = op.plateBoxes;
      } else {
        final photo = widget.photo!;
        path =
            photo.localPath ??
            (_downloaded = await PlateTools.download(photo.url));
      }
      final copy = prepared ? path : await PlateTools.prepare(path);
      final size = await PlateTools.size(copy);
      final boxes = initial.isNotEmpty
          ? initial
          : await PlateTools.detect(copy);
      if (!mounted) return;
      setState(() {
        _copy = copy;
        _size = size;
        _boxes = [...boxes];
        _found = initial.isNotEmpty ? 0 : boxes.length;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Снимок не открылся. Проверьте связь и попробуйте ещё раз';
        });
      }
    }
  }

  void _toggleNoPlate() => setState(() {
    if (_noPlate) {
      _noPlate = false;
      _boxes = _stashed;
    } else {
      _noPlate = true;
      _stashed = _boxes;
      _boxes = [];
    }
    _selected = null;
  });

  void _addBox() => setState(() {
    _noPlate = false;
    _boxes = [..._boxes, const Rect.fromLTWH(0.3, 0.44, 0.4, 0.12)];
    _selected = _boxes.length - 1;
  });

  void _removeSelected() => setState(() {
    final i = _selected;
    if (i == null) return;
    _boxes = [..._boxes]..removeAt(i);
    _selected = null;
  });

  /// Правка рамки — от текущего состояния, а не от снимка в замыкании
  /// жеста: между двумя отрисовками приходит несколько сдвигов пальца, и
  /// счёт от рамки последней отрисовки терял все, кроме последнего.
  void _updateBox(int i, Rect Function(Rect current) change) => setState(() {
    _boxes = [..._boxes]..[i] = change(_boxes[i]);
  });

  Future<void> _upload() async {
    final copy = _copy;
    if (copy == null) return;
    setState(() => _saving = true);
    String? masked;
    try {
      masked = _boxes.isEmpty ? copy : await PlateTools.mask(copy, _boxes);
      if (_isDraft) {
        await widget.store.finishPlateCheck(
          widget.draftClientId!,
          maskedPath: masked,
          plateBoxes: _boxes,
        );
      } else if (_boxes.isNotEmpty) {
        await widget.store.replaceWithMasked(
          widget.panelId,
          widget.photo!,
          masked,
        );
      }
      _done = true;
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось закрасить номер — попробуйте ещё раз'),
          ),
        );
      }
    } finally {
      // очередь хранит свою копию файла — временные убираем
      _deleteTemp(masked);
      if (mounted) setState(() => _saving = false);
    }
  }

  void _deleteTemp(String? masked) {
    final source = _isDraft
        ? widget.store.queuedPhoto(widget.draftClientId!)?.path
        : widget.photo!.localPath;
    for (final path in {masked, _copy, _downloaded}) {
      if (path == null || path == source) continue;
      try {
        File(path).deleteSync();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    // закрыли без «Закрасить и загрузить» — черновик ждёт дальше, с этими же рамками
    if (_isDraft && !_done && !_loading) {
      unawaited(
        widget.store.keepDraft(
          widget.draftClientId!,
          _noPlate ? const [] : _boxes,
        ),
      );
    }
    if (!_done) _deleteTemp(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DetailHead(
              eyebrow: widget.title,
              title: 'Номер на фото',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final error = _error;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              error,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colors.text2),
            ),
            const SizedBox(height: 14),
            CtaGhost(label: 'Повторить', onPressed: _load),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Center(
              child: AspectRatio(
                aspectRatio: _size.width / _size.height,
                child: LayoutBuilder(
                  builder: (context, constraints) => _Canvas(
                    path: _copy!,
                    area: constraints.biggest,
                    boxes: _boxes,
                    selected: _selected,
                    onSelect: (i) => setState(() => _selected = i),
                    onChanged: _updateBox,
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
          child: Text(
            _hint(),
            style: TextStyle(fontSize: 12.5, color: context.colors.text2),
          ),
        ),
        Padding(
          // снизу — воздух до разделителя нижней кнопки: без него пилюли
          // сливались с ней
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AppChip(
                key: const ValueKey('plate-add'),
                label: '+ Рамка',
                on: false,
                onTap: _saving ? null : _addBox,
              ),
              if (_selected != null)
                AppChip(
                  key: const ValueKey('plate-remove'),
                  label: 'Убрать рамку',
                  on: false,
                  onTap: _saving ? null : _removeSelected,
                ),
              AppChip(
                key: const ValueKey('plate-none'),
                label: 'Номера в кадре нет',
                on: _noPlate,
                onTap: _saving ? null : _toggleNoPlate,
              ),
            ],
          ),
        ),
        BottomCta(
          children: [
            CtaPrimary(
              key: const ValueKey('plate-upload'),
              label: _boxes.isEmpty
                  ? 'Загрузить без закрашивания'
                  : 'Закрасить и загрузить',
              loading: _saving,
              onPressed: _boxes.isNotEmpty || _noPlate ? _upload : null,
            ),
          ],
        ),
      ],
    );
  }

  String _hint() {
    if (_noPlate) {
      return 'Снимок уйдёт как есть. Номер всё-таки виден — снимите отметку '
          'и выделите его.';
    }
    if (_boxes.isEmpty) {
      return 'Номер не найден. Выделите его рамкой или отметьте, что номера '
          'в кадре нет.';
    }
    final lead = _found > 0 ? 'Номер найден — закрашенное' : 'Закрашенное';
    return '$lead уйдёт в отчёт. Двигайте рамку, тяните за угол, чтобы '
        'закрыть номер целиком.';
  }
}

/// Снимок и рамки поверх: тап выбирает рамку, перетаскивание двигает,
/// уголок справа снизу меняет размер. Рамки — в долях кадра.
class _Canvas extends StatelessWidget {
  const _Canvas({
    required this.path,
    required this.area,
    required this.boxes,
    required this.selected,
    required this.onSelect,
    required this.onChanged,
  });

  final String path;
  final Size area;
  final List<Rect> boxes;
  final int? selected;
  final ValueChanged<int?> onSelect;
  final void Function(int index, Rect Function(Rect current) change) onChanged;

  static const _minSide = 0.04;

  /// Поле касания уголка — палец, а не 22 точки кружка.
  static const _handleHit = 48.0;

  Rect _clamp(Rect r) {
    final w = r.width.clamp(_minSide, 1.0);
    final h = r.height.clamp(_minSide, 1.0);
    final left = r.left.clamp(0.0, 1.0 - w);
    final top = r.top.clamp(0.0, 1.0 - h);
    return Rect.fromLTWH(left, top, w, h);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onSelect(null),
      child: Stack(
        // уголок рамки у края снимка не обрезается
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(File(path), fit: BoxFit.fill),
            ),
          ),
          for (final (i, box) in boxes.indexed) ...[
            Positioned(
              left: box.left * area.width,
              top: box.top * area.height,
              width: box.width * area.width,
              height: box.height * area.height,
              child: GestureDetector(
                key: ValueKey('plate-box-$i'),
                onTap: () => onSelect(i),
                onPanStart: (_) => onSelect(i),
                onPanUpdate: (d) => onChanged(
                  i,
                  (current) => _clamp(
                    current.shift(
                      Offset(d.delta.dx / area.width, d.delta.dy / area.height),
                    ),
                  ),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    // так снимок и уйдёт: номер не виден
                    color: context.colors.bg0,
                    border: Border.all(
                      color: context.colors.statusProgress,
                      width: i == selected ? 2.5 : 1.5,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
            // уголок — отдельно от рамки и с полем касания вокруг угла:
            // внутри рамки ловилась только его внутренняя четверть (касание
            // за границей виджета Flutter не доставляет)
            Positioned(
              left: box.right * area.width - _handleHit / 2,
              top: box.bottom * area.height - _handleHit / 2,
              width: _handleHit,
              height: _handleHit,
              child: GestureDetector(
                key: ValueKey('plate-resize-$i'),
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => onSelect(i),
                onPanUpdate: (d) => onChanged(
                  i,
                  (current) => _clamp(
                    Rect.fromLTRB(
                      current.left,
                      current.top,
                      current.right + d.delta.dx / area.width,
                      current.bottom + d.delta.dy / area.height,
                    ),
                  ),
                ),
                child: Center(
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: context.colors.statusProgress,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
