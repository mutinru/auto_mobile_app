import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:auto_podbor_mobile/data/mock_inspection_repository.dart';
import 'package:auto_podbor_mobile/models/inspection_overview.dart';
import 'package:auto_podbor_mobile/models/photo_slot.dart';
import 'package:auto_podbor_mobile/state/inspection_op.dart';
import 'package:auto_podbor_mobile/state/inspection_store.dart';

/// Медиа самого осмотра: общий вид машины, голосовой итог и черновики
/// снимков, ждущие проверки номера. Как на сервере — не пункты.
void main() {
  late MockInspectionRepository repo;
  late InspectionStore store;

  setUp(() async {
    repo = MockInspectionRepository.blank();
    store = InspectionStore(repo);
    await store.load();
  });

  Future<InspectionOverview> server() async =>
      (await repo.fetchInspection()).overview;

  test('ракурс заменяет прежний, дополнительные — до лимита', () async {
    await store.uploadOverviewPhoto(PhotoSlot.rear, '/tmp/rear.jpg');
    await store.uploadOverviewPhoto(PhotoSlot.left, '/tmp/left.jpg');
    await store.uploadOverviewPhoto(PhotoSlot.left, '/tmp/left2.jpg');
    for (var i = 0; i < 4; i++) {
      await store.uploadOverviewPhoto(null, '/tmp/extra$i.jpg');
    }
    // ответ очереди приходит событием
    await pumpEventQueue();

    final overview = store.overview;
    expect(
      overview.photos.where((p) => p.slot == PhotoSlot.left),
      hasLength(1),
    );
    expect(overview.extras, hasLength(4));
    expect(overview.canAddExtra, isFalse);
    // ракурсы — перед дополнительными
    expect(overview.photos.first.slot, PhotoSlot.rear);
    expect((await server()).photos, hasLength(6));
    // пункты общий вид не трогает
    expect(store.panels.every((p) => p.photos.isEmpty), isTrue);
    expect(store.evaluatedCount, 0);
  });

  test('удаление фото общего вида', () async {
    await store.uploadOverviewPhoto(PhotoSlot.right, '/tmp/right.jpg');
    await pumpEventQueue();
    final photo = store.overview.photoFor(PhotoSlot.right)!;

    await store.deleteOverviewPhoto(photo);
    await pumpEventQueue();

    expect(store.overview.isEmpty, isTrue);
    expect((await server()).isEmpty, isTrue);
  });

  test('голосовой итог: запись заменяется, удаление', () async {
    await store.uploadSummaryAudio('/tmp/a.m4a', 30);
    await store.uploadSummaryAudio('/tmp/b.m4a', 45);
    await pumpEventQueue();
    expect(store.summaryAudio?.seconds, 45);
    expect((await repo.fetchInspection()).summaryAudio?.seconds, 45);

    await store.deleteSummaryAudio();
    await pumpEventQueue();
    expect(store.summaryAudio, isNull);
    expect((await repo.fetchInspection()).summaryAudio, isNull);
  });

  test('черновик не уходит, пока не нажали «Закрасить и загрузить»', () async {
    final clientId = (await store.addPhotoDraft(
      null,
      '/tmp/front.jpg',
      slot: PhotoSlot.front,
    ))!;
    // виден у исполнителя, но с пометкой и не на сервере
    final draft = store.overview.photoFor(PhotoSlot.front)!;
    expect(draft.awaitsPlateCheck, isTrue);
    expect(store.drafts.single.clientId, clientId);
    expect(store.pendingCount, 1);
    expect(store.canSendReport, isFalse);

    // другие действия идут, черновик ждёт
    await store.uploadOverviewPhoto(PhotoSlot.left, '/tmp/left.jpg');
    expect((await server()).photos.map((p) => p.slot), [PhotoSlot.left]);
    expect(store.pendingCount, 1);

    // закрыли «Номер на фото» — рамки запомнились
    await store.keepDraft(clientId, const [Rect.fromLTRB(0.3, 0.5, 0.7, 0.6)]);
    expect(store.queuedPhoto(clientId)!.plateBoxes, hasLength(1));
    expect(store.queuedPhoto(clientId)!.draft, isTrue);

    await store.finishPlateCheck(
      clientId,
      maskedPath: '/tmp/front.masked.jpg',
      plateBoxes: const [Rect.fromLTRB(0.3, 0.5, 0.7, 0.6)],
    );
    await pumpEventQueue();

    expect(store.drafts, isEmpty);
    expect(store.pendingCount, 0);
    expect(
      (await server()).photos.map((p) => p.slot),
      containsAll([PhotoSlot.front, PhotoSlot.left]),
    );
    expect(store.overview.photoFor(PhotoSlot.front)!.awaitsPlateCheck, isFalse);
  });

  test('черновик бампера — фото пункта, а не общего вида', () async {
    final clientId = (await store.addPhotoDraft(
      'front_bumper',
      '/tmp/bumper.jpg',
    ))!;
    final bumper = store.panelById('front_bumper');
    expect(bumper.photos.single.awaitsPlateCheck, isTrue);
    expect(store.overview.isEmpty, isTrue);

    await store.finishPlateCheck(clientId);
    await pumpEventQueue();

    expect(store.panelById('front_bumper').photos.single.isPending, isFalse);
    expect(store.drafts, isEmpty);
  });

  test('черновик переживает перезапуск: ракурс, пометка и рамки в JSON', () {
    const op = AddPhotoOp(
      id: 3,
      panelId: null,
      clientId: 'c1',
      path: '/q/c1.jpg',
      slot: PhotoSlot.rear,
      draft: true,
      plateBoxes: [Rect.fromLTRB(0.1, 0.2, 0.3, 0.4)],
    );
    final restored = InspectionOp.fromJson(op.toJson()) as AddPhotoOp;

    expect(restored.panelId, isNull);
    expect(restored.slot, PhotoSlot.rear);
    expect(restored.draft, isTrue);
    expect(restored.held, isTrue);
    expect(restored.prepared, isFalse);
    expect(restored.plateBoxes.single, const Rect.fromLTRB(0.1, 0.2, 0.3, 0.4));

    final view = applyPendingOverview(InspectionOverview(), [restored]);
    expect(view.photoFor(PhotoSlot.rear)!.awaitsPlateCheck, isTrue);
  });
}
