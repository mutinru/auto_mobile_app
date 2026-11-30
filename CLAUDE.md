# CLAUDE.md

Guidance for Claude Code when working in this repository.

**Факты о приложении — в `README.md`**: запуск, адрес бекенда, демо-аккаунты,
структура `lib/`, доменная модель, схема навигации, известные ограничения.
Прочитай его первым. Здесь — правила работы и места, где легко сломать что-то
молча.

## Границы репозитория

Это Flutter-клиент. **Бекенд — отдельный приватный репозиторий** (Laravel 13,
JSON API, Sanctum). Его кода здесь нет; если задача упирается в поведение API,
скажи об этом, а не выдумывай эндпоинт.

`design/` — статичные HTML-макеты, **источник правды по дизайну**. Экраны, цвета
(`lib/theme/app_colors.dart`) и шрифты перенесены оттуда, схема кузова в
`lib/widgets/car_schematic.dart` — пути из макета один в один. **Загляни в макет
прежде чем придумывать вёрстку**; что из них реализовано, а что нет — в
`design/README.md`.

Комментарии в коде и строки для пользователя — **на русском**.

## Рабочий процесс

```bash
flutter analyze
flutter test                   # suites на мок-репозиториях, бекенд не нужен
flutter run -d emulator-5554
```

`test/integration/` помечены тегом `integration` и в обычном `flutter test`
пропускаются (`dart_test.yaml`) — прогон должен быть полностью зелёным. Против
поднятого засиданного бекенда: `flutter test --run-skipped -t integration`.
Без `--flavor` `ApiConfig` берёт dev (в релизной сборке — prod). Тест, который
правит данные, всё равно проверяет `ApiConfig.isDev` и отказывается работать
с prod (образец — `api_repository_test.dart`). Осмотр он находит через `/orders/assigned`, а не по
номеру, и возвращает правки назад.

`adb` **не в PATH**, он лежит в `/android/SDK/platform-tools/adb` (путь к SDK
прописан в `~/.config/flutter/settings`):

```bash
ADB=/android/SDK/platform-tools/adb
$ADB -s emulator-5554 shell input tap <x> <y>
$ADB -s emulator-5554 exec-out screencap -p > shot.png
```

Координаты тапов — **в пикселях устройства** (1080×2400 на этом эмуляторе), а не
в масштабе картинки, которую читаешь обратно. Скриншоты проверки клади в
`screenshots/` (папка под игнором, в коммит не уедет).

Не коммить и не пушить без явной просьбы.

## Инварианты — сломать легко, заметить трудно

1. **Статус детали вычисляется, а не хранится.** Правда — только
   `InspectionPanel.condition` (A/B/C/D) или отметка «не проверено»
   (`notCheckedReason`, только у `skippable` — тест-драйв; они
   взаимоисключающие, отметка снимает дефекты), `PanelStatus` выводится из них
   (`lib/models/panel_condition.dart`, `panel_status.dart`). Подтверждённую
   деталь даёт только сервер: ответ мутации — деталь целиком, стор подменяет
   её. Единственный локальный расчёт статуса и `missing` — `applyPending`
   (`lib/state/inspection_op.dart`), и только поверх действий очереди,
   которых сервер ещё не видел (ревью №12); правило — зеркало
   `PanelCondition.requiresPhoto/requiresDefect` ↔ `App\Enums\PanelCondition`.
   Больше нигде статус не считай.
2. **Детали адресуются стабильным кодом, а не id.** `InspectionPanel.id` — это
   `front_bumper`, `hood`, … из `BodyPanelType.code` на бекенде, а не число.
3. **Рейтинг исполнителя, срывы и `canReview` считает сервер.** Мутация отзыва
   возвращает заказ целиком — подменяй его, а не пересчитывай среднее или
   счётчики локально (как и статус детали). `UserSummary.missedOrdersCount`
   == null значит «этому зрителю не положено» (не заказчик) — не подставляй 0.
4. **Энамы Dart и PHP — ручные зеркала.** Пара живёт в репозитории бекенда
   (`CodeChannel` ↔ `App\Sms\CodeChannel`, остальные ↔ `App\Enums\*`, в том
   числе `ConversationType` и `ChatRole` чата, `NotificationType` ленты,
   `VinKind`, `PanelStatus` (с `notChecked`), `NotCheckedReason` и
   `PhotoSlot` (ракурс общего вида); `PushProvider` ↔ `App\Push\PushProvider`).
   Меняя энам здесь, скажи пользователю: парная правка сама себя не сделает.
   Так же зеркалится лимит фото на деталь: `InspectionPanel.maxPhotos` ↔
   `Photo::MAX_PER_PANEL`, срок осмотра `maxInspectionDaysAhead` ↔
   `InspectionDay::MAX_DAYS_AHEAD`, `CheckoutMethod` и `PaymentStatus` ↔
   `App\Payments\Checkout` и константы `App\Models\Payment`, `ReceiptStatus`
   ↔ константы `App\Models\Receipt` (чек об оплате; pending/registering/failed
   для покупателя — одно «оформляется»).
   Коды документов `LegalDocument` (`lib/models/legal_text.dart`) ↔ ключи
   `config/legal.php`, блоки `LegalBlock` ↔ `App\Legal\LegalDocuments`.
   Документы открывает только `openLegalDocument` своим экраном, не браузер.
   `OrderStatus.closed` ↔ `App\Enums\OrderStatus::Closed` (подбор закрыт без
   покупки, время — `closed_at` → `Order.selectionClosedAt`), причина —
   `SelectionCloseReason` ↔ `App\Enums\SelectionCloseReason`. Жалобы:
   `ComplaintSubject`, `ComplaintReason`, `ComplaintStatus`
   (`lib/models/complaint.dart`) ↔ `App\Enums\Complaint*`; жалобы и
   блокировки — `SafetyRepository` (`store.safety`), меню «⋯» —
   `UserMenuButton`/`ComplainMenuButton`, скрытое модератором — флаги
   `hidden`/`contentHidden` с сервера и `hiddenByModeratorText`.
   `OrderStatus.reportReview` ↔ `OrderStatus::ReportReview` — отчёт нового
   исполнителя на проверке у сервиса; доработку отличает только
   `Order.reportRework` (у исполнителя), подсказку «отчёт проверят» —
   `Order.reportModerated`: правило «кого проверяем» не считай на клиенте. Незнакомое
   значение статуса — `unknown` («обновите приложение»), а не ближайший
   знакомый статус.
   Доступ к заказам платных городов: `ExecutorAccessState` (с `reserved`),
   `ExecutorPlanKind` (`lib/models/executor_access.dart`) ↔
   `App\Enums\ExecutorAccessState`, `ExecutorPlanKind`, `OrderAction.respond`
   и `withdrawResponse` ↔ ключи `respond`/`withdraw_response` `OrderActions`,
   `OrderResponseStatus.withdrawn` ↔ `OrderResponseStatus::Withdrawn`,
   `ExecutorAccessSummary.reserved` ↔ `reserved` в `/me`, типы
   `cityPaidSoon`/`subscriptionEnding`/`packLastOrder`.

## Ловушки

README перечисляет ограничения приложения; здесь — что с ними делать.

- **`ApiInspectionRepository` требует `inspectionId`** — бери его у кандидата
  заказа (`OrderCar.inspectionId`). Не возвращай значение по умолчанию: раньше
  забытый id молча уводил на осмотр №1, чужой.
- **Кандидат подбора приходит с осмотром.** `addCar` — один запрос: сервер
  создаёт машину и осмотр вместе, у ответа уже есть `inspectionId`, и
  карточка сразу открывает осмотр. `startInspection` — только разовый
  осмотр (VIN и пробег обязательны); у подбора сервер ответит 422. Не
  возвращай второй вызов: сбой между ними оставлял кандидата без осмотра.
- **Без `finally` экран виснет на спиннере.** Добавляя загрузку, сразу пиши
  `try/catch/finally`, текст через `apiErrorText` и блок ошибки с «Повторить» —
  образцы: `OrderStore.loadAvailableOrders()`, `OrderDetailController.load()`.
  `InspectionStore.load()` ошибку не пробрасывает, а кладёт в `loadError`:
  экраны осмотра обязаны рисовать именно его, `catch` вокруг `load()`
  бесполезен (гейт на `car == null` оставит спиннер).
- **Списки с сервера — через `parseList`** (`lib/data/json_list.dart`): битый
  элемент пропускается с записью в лог, а не роняет весь экран (ревью №35).
  Исключение — детали осмотра и каталог дефектов: пропущенная деталь дала бы
  неполный отчёт. Новая модель — `?` у всего, что сервер может не прислать
  (как `CurrentUser.email`: у входа по телефону почты нет), или генерация
  (`json_serializable`); не объявляй поле обязательным «на всякий случай».
- **Контракт с сервером — `test/api_contract_test.dart`** (ревью №43). Снимки
  `test/fixtures/api/*.json` — настоящие ответы, их пишет `ApiContractTest`
  бекенда и копирует `make contract-sync` (из корня бекенда). Руками не правь.
  Тест разбирает их настоящими `ApiClient` и репозиториями и падает на
  пропущенном элементе `parseList`, коротком списке, статусе `unknown` и
  запросе не по тому пути. Упал после синхронизации — приложение не
  разбирает новый ответ: чини разбор, а не снимок. Новая модель с сервера —
  снимок на бекенде и строка в `registry` теста.
- **В сеть — только через `HttpTransport`** (`lib/data/http_transport.dart`):
  там таймауты (30 с, загрузки — 3 мин), без них на плохой сети спиннер висел
  бесконечно. Не зови `http.get/post/…`, `http.Client()` и `.send()` в обход —
  это ловит `test/http_transport_test.dart`. Запросы к API — через `ApiClient`
  (`get/post/patch/delete`, файлы — `multipart`); транспорт напрямую — только у
  `AuthService` (от него зависит сам клиент). Гостевая витрина в сеть не
  ходит: это вымышленный пример (`ShowcaseDemo`) — реальные заказы и имена
  гостю не показываем (ст. 10.1 152-ФЗ), пометку «Пример» не убирай. В
  `AuthService` — только сессия: вход по коду, `/me`, `/logout`. Правки
  профиля (имя, аватар, номер, реквизиты, пуши, подписка, удаление аккаунта)
  — `ProfileRepository` через `ApiClient` (ревью №40), экраны берут его
  `ProfileRepository.of(auth)`, тесты подменяют `ProfileRepository.factory`.
  Новый запрос профиля — туда, не в `AuthService`.
- **Ключ повтора ставит только `ApiClient`** (ревью №17,
  `IdempotencyKeys`): не добавляй `Idempotency-Key` руками и не создавай
  `IdempotencyKeys` в экранах — повтор после обрыва должен прийти с тем же
  ключом, а это знает лишь общий `IdempotencyKeys.instance`. Мутация мимо
  `ApiClient` (сессионные запросы `AuthService`) ключа не получает. 409 сервер
  отдаёт только как «запрос с этим ключом ещё идёт»: `ApiClient` ждёт и
  повторяет, `multipart` не ждёт — поток файла не перечитать. Имя заголовка,
  смысл 409 и срок (`IdempotencyKeys.ttl` < суток сервера) — зеркало
  `App\Http\Middleware\Idempotent`.
- **Бэкап Android выключен намеренно** (`allowBackup`, `fullBackupContent`,
  `res/xml/data_extraction_rules.xml` — на 12+ без правил перенос
  телефон-к-телефону идёт и при `allowBackup="false"`). Файл
  `flutter_secure_storage` перенёсся бы без ключа из Keystore, и токен уехал
  бы на чужое устройство. Не включай и не ослабляй правила.
- **Номер сборки — только из Makefile** (`--build-number` = число коммитов),
  не правь `+1` в `pubspec.yaml`. Сервер сравнивает его с `min_build`;
  заголовок `X-App-Build` ставит только `HttpTransport.send`, а ответ 426
  там же включает `AppUpdate.required` — экран обновления (`UpdateGate` в
  `MaterialApp.builder`) встаёт вместо навигатора и обратно не снимается.
  Проверку prod-release (ключ, номер ≠ 1) держит `android/app/build.gradle.kts`.
- **401 — только через `AuthService.expireSession()`.** `ApiClient` делает это
  сам (`ApiClient.failure`, в том числе у загрузок). Запрос мимо `ApiClient`
  (только сессионные запросы `AuthService`) обязан на 401 звать `expireSession()` — иначе
  протухшая сессия снова станет тупиком. Уводит на вход корень (`_RootGateState._onAuthChanged`), не
  экран. И наоборот: **стирать сессию — только на 401**. Нет сети, таймаут или
  5xx — не повод (502 во время выкатки разлогинил бы всех).
- **428 `legal_consent_required` — не принята новая редакция документов.**
  `ApiClient.failure` (как с 401) зовёт `AuthService.requireLegalAcceptance()`,
  флаг ещё ставит `legal.needs_acceptance` из `/me`; пока
  `needsLegalAcceptance`, `_RootGate._syncLegalGate` держит поверх стека
  `LegalUpdateScreen` (маршрут, не подмена навигатора — идущий осмотр под ним
  жив), пуш-тапы откладывает. Снимает его только профиль с принятой редакцией
  (`ProfileRepository.acceptLegal` → `applyUser`) или конец сессии. Очередь
  осмотра на 428 встаёт на паузу (не отказ — иначе снимки пропадут), после
  принятия `main.dart` зовёт `flushAll`. Код — зеркало
  `RequireLegalConsent::CODE` (`LegalAcceptance.requiredCode`); 428 — не
  повод стирать сессию. Тексты подтверждений выхода и удаления — общие
  (`widgets/account_confirm.dart`) у профиля и этого экрана.
- **Вошёл — не значит есть `auth.user`.** После офлайн-старта токен есть, а
  профиля нет, пока `ApiClient` не догрузит его через `ensureUser()`. Читай
  `auth.user?.id`, не `auth.user!`; запрос мимо `ApiClient` профиль не поднимет.
- **Стор заказов — один на сессию входа** (`OrderSession`, `_orders.store` в
  `_RootGate`, ревью №41). Не создавай `OrderStore` в экранах и в `_RootGate`
  мимо него: экран заказа обновляет списки через `replaceOrder`, и чужой стор
  этого не увидит — список под ним покажет старое до опроса. Выход, удаление
  аккаунта и 401 стор сбрасывают; ответ, пришедший после этого, освобождённый
  стор молча пропускает. Виджет-тесты по-прежнему собирают `OrderStore` сами.
- **Свежесть экранов заказа — от событий, таймер — страховка** (ревью №42).
  Видимый экран перечитывается, когда растёт счётчик непрочитанных: пуш
  сразу его переспрашивает, без пуша — опрос счётчика раз в минуту
  (`PolledUnread`). Таймер `AutoRefresh.pollInterval` — раз в 2 минуты, для
  изменений без уведомления. Новому экрану, которому нужна свежесть, —
  миксин `AutoRefresh`, а не свой таймер. Опрос счётчиков не замедляй: при
  заглушённой категории (`mutesPush` на сервере) или без сервисов пушей он
  единственный сигнал, а запрос лёгкий.
- **Мок — общая фикстура всех виджет-тестов** (ревью №39). Данные —
  `lib/data/mock_fixtures.dart` (`MockFixtures.orders()`, пользователи, отчёты
  по VIN): новая запись двигает вёрстку и ломает чужие `find.text` в соседних
  suites — прогоняй `flutter test` целиком. Состояние — общий мир
  `MockBackend` (заказы, платежи, покупки по VIN), поведение — моки по
  доменам над ним (`MockOrderRepository`, `MockPaymentRepository`,
  `MockVinReportRepository`, …); побочные эффекты оплаты — `MockBackend.settle`.
  Стор в тестах — `mockStore()` из `test/support/stores.dart`: все моки над
  одним миром.
- **Репозиторий — по домену** (ревью №39): `OrderRepository` — заказы;
  отзывы исполнителя — `ReviewRepository`, отчёты по VIN —
  `VinReportRepository`, платежи — `PaymentRepository`, `/config` —
  `ConfigRepository`. Экран берёт узкий из стора (`store.payments`,
  `store.vinReports`, …). Новый метод API — в репозиторий своего домена, не в
  `OrderRepository`.
- **Ошибки запросов — через `widgets/api_error.dart`**: `showApiError(context, e)`
  (SnackBar) или `apiErrorText(e)` (строка в форме). Не печатай `'$e'` — это
  сырой `ApiException(422): {json}`. Ошибки 422 по полям —
  `ApiException.fieldErrors` (образец — `RespondSheet`, `payout_sheet.dart`).
  Сбой не запроса (распознавание VIN) — свой текст, не
  `apiErrorText`.
- **Непрочитанные поддержки — только с сервера** (`SupportUnread.refresh`),
  локально не уменьшай: чат сам отмечает прочитанное, а при его закрытии
  счётчик переспрашивает сервер. Новый вход в чат поддержки оборачивай в
  `SupportUnreadBadge`, иначе ответ оператора там не будет виден. Новый
  `ChatStore` открывай как `_openChat` в `support_sheet.dart` — с
  `unread.chatOpen`.
- **Непрочитанные уведомления — тоже только с сервера.** `NotificationStore`
  подменяет уведомление ответом `markRead` и отдаёт число в бейдж через
  `PolledUnread.report()`; не вычитай локально. Новый раздел с шапкой — добавь
  `NotificationBell` рядом с профилем, ленту открывай `openNotifications()`
  (репозиторий берётся из scope до маршрута, а не в builder).
- **Firebase — только через `PushService`/`PushMessaging`** (`lib/push/`), не
  зови `FirebaseMessaging` из экранов: в тестах Firebase нет, а сбой
  инициализации должен лишь выключать пуши. Тап по пушу не открывает экран из
  обработчика FCM — он становится `PushTarget` и уходит в `_RootGate._openPush`.
  Новый тип пуша — разбор в `PushTarget.fromData` и ветка там же.
- **Выход на телефоне ≠ выход на сервере.** Пока сессия жива, на телефон идут
  пуши вышедшего, поэтому `logout()` оставляет токен в долге
  (`pending_logouts`), пока `/logout` не пройдёт (повтор — `restore()` и вход),
  а при сбое `PushService` гасит пуш-токен (`addLogoutFallback` →
  `deleteToken`). Не делай выход «локальным без долга» и не зови fallback,
  когда уже вошли снова: токен переехал к новой сессии.
- **Фото чата — только с `ChatRepository.imageHeaders`.** Они на приватном
  диске: `Image.network(url)` без Bearer получит 401 и молча нарисует заглушку.
  Адрес бери из `ChatAttachment.url` (уже переписан на `ApiConfig.origin`), а не
  из сырого JSON.
- **Фото детали из галереи — с пометкой** (ревью №33): `uploadPhoto(source:
  PhotoSource.gallery, takenAt: photoTakenAt(path))` — дату читает телефон из
  EXIF до сжатия, потому что `compressForUpload` шлёт копию без EXIF.
  `keepExif: true` не включай: пиксели уже повёрнуты (`autoCorrectionAngle`),
  а тег поворота остался бы — кадр повернулся бы дважды. Пометку в отчёте
  (`PhotoSourceBadge`, подпись `photoSourceCaption`) не убирай: заказчик по
  ней решает, доверять ли снимку.
- **Мутации осмотра — только через очередь** (`InspectionOutbox`, ревью №12).
  Стор кладёт действие в очередь и сразу показывает его; экран Future мутации
  не ждёт (без сети это минуты) и ошибок не ловит — отказ сервера приходит в
  `InspectionStore.rejections` (снекбар `listenRejections`). Очередь исполнителя
  — из `InspectionOutboxes.instance.forInspection(id)`: она переживает экран и
  перезапуск; без неё — в памяти (тесты). Новое действие осмотра — новый
  `InspectionOp` (JSON, `applyPending`, исход в `_send`), не прямой вызов
  репозитория. Медиа самого осмотра — как на сервере: действие без пункта
  (`panelId == null`) — фото общего вида (`InspectionOverview`, ракурс
  `PhotoSlot`) или голосовой итог (`SummaryAudio`), поверх —
  `applyPendingOverview`/`applyPendingSummary`. Это не пункты: в схему,
  список и счётчики их не добавляй.
  **Номер на фото** — только экран «Скрыть номер» (`PlateMaskScreen`,
  инструменты — `PlateTools`, подменяются в тестах). Кадры, где номер
  ждут, — одно правило `expectsPlate()` (бамперы, общий вид спереди и
  сзади): такой снимок ложится черновиком (`AddPhotoOp.draft`) и не уходит,
  пока исполнитель не нажмёт «Загрузить»; «Номера в кадре нет» только
  снимает рамки. Закрашивается сжатая копия, она и уходит
  (`prepared` — не пережимать). Черновики держат отчёт (они в очереди) и
  видны в «Осталось исправить» и сводке. Повтор загрузки фото — только с `clientId` (сервер не создаст
  дубль). Отчёт отправляется только при `canSendReport` (очередь пуста).
  Без сети осмотр открывается из копии (`InspectionCache`, `offline` в снимке);
  выход её стирает, очереди — нет. В виджет-тестах стор с очередью создавай в
  той же зоне, где он работает: созданный в часах теста и вызванный из
  `runAsync` повиснет.
- **`InspectionStore(readOnly: true)`** — осмотр только для просмотра (заказчик
  подбора). Экраны осмотра гасят мутации по `store.readOnly`; добавляя новую
  мутацию, проверь этот флаг, иначе сервер ответит 403.
- **Голосовая заметка — `InspectionPanel.audioNoteUrl`, подписанная ссылка**:
  Bearer не нужен, но она живёт около часа. Не кешируй деталь дольше — после
  истечения перезагружай осмотр. Плеер и рекордер (`widgets/audio_note.dart`)
  создаются по первому нажатию: в виджет-тестах плагинов нет, созданный при
  сборке плеер уронит тест. `AudioNoteEditor` на экране детали — с ключом по
  коду детали: «Дальше» посреди записи должно её отменить, а не отправить
  на соседнюю деталь.
- **Новое обращение к камере, галерее, микрофону и т. п. на iOS — сначала ключ
  `NS*UsageDescription` в `ios/Runner/Info.plist`**, иначе iOS убьёт приложение
  при первом запросе. Минимальная версия iOS — 15.5 (ML Kit): её держат
  `project.pbxproj` и `ios/Podfile`, понижать нельзя.
- **Верификация — не защита на клиенте.** Гейт на `NearbyOrdersScreen` чисто
  клиентский; на экране карты (`AvailableOrdersScreen`, вход спрятан) его нет —
  возвращая вход, верни и гейт. Сервер проверяет её при отклике, только если
  включён `EXECUTOR_VERIFICATION_REQUIRED`.
- **Город осмотра — `Order.cities.first`, а не начало `address`.** Адрес —
  улица и дом без города, и до выбора исполнителя сервер его не отдаёт; строку
  «Химки, ул. Ленина, 5» собирает `Order.fullAddress`. Подсказки адреса
  (`AddressRepository`) не бросают: пустой ответ — обычное поле.
- **Лента «Заказы рядом» фильтруется и листается сервером**: фильтр уходит
  параметрами (`NearbyFilter.toQuery`), числа «свободные · N» и счётчик шторки
  — из ответа (`availableAll`, `/orders/available/count`), варианты городов и
  марок — фасеты сервера. Не фильтруй загруженный список на клиенте: это
  одна страница. `applyNearbyFilter` живёт только для `MockOrderRepository`.
  `NearbyWhen.apiValue`/`NearbySort.apiValue` — зеркала `AvailableOrders` на
  бекенде.
  Фильтры (и «Мало откликов») — `NearbyFilterStore` на сессию входа
  (`OrderSession.nearbyFilters`), на устройство не пишутся: после запуска
  лента снова с города по GPS. Первый запрос — только после
  `NearbyFilterStore.prepare()` (город по GPS ≤ 5 с), «Сбросить» — через
  `reset()` с тем же ожиданием; пока стор ждёт GPS, `NearbyFeedController`
  запросов не шлёт. Не возвращай запрос «сразу, потом с городом» — лента
  прыгала со всех городов на свой.
- **VIN снимает исполнитель — только через `VinCapture`** (`widgets/vin_capture.dart`):
  снимок таблички обязателен, текст распознаёт ML Kit, правится руками. Он
  нужен и кандидату подбора (`StartInspectionScreen` → `addCar`), и старту
  разового осмотра (`CarVinScreen` → `startInspection(vin:)`), одной формой
  через `ApiClient.multipart`. VIN заказчика исполнителю не подставляй — иначе его не сверят
  с машиной. `VinKind` — зеркало `App\Enums\VinKind`. Фото таблички —
  подписанная ссылка `vinPhotoUrl`, Bearer не нужен.
  Снимает своя камера с рамкой (`VinCameraScreen`, плагин `camera`):
  распознаётся вырезка рамки (`cropFrame` → `recognizeNear`, пусто — весь
  кадр), а на сервер уходит весь кадр, сжатый при отправке. Пересчёт рамки — только
  `widgets/vin_frame.dart`, в два шага: экран → доли превью (`frameInImage`,
  превью растянуто по `BoxFit.cover`) → доли снимка (`previewToImage`, по
  настоящему размеру снимка: превью 16:9, снимок часто 4:3). Строки текста
  идут в разбор от ближайшей к центру рамки (`textNearest`) — не подавай
  `extractVin` плоский текст ML Kit со снимка с рамкой, иначе победит верхняя
  надпись шильдика. Камера создаётся только на этом экране — в виджет-тестах
  плагина нет. После снимка всегда шторка сверки «Всё верно»: догадку
  (`guessVin`) показывай как неуверенную, номер не принимай без проверки
  формата.
- **Снимки осмотра на сервер — только через `withUploadCopy`**
  (`lib/data/photo_upload.dart`): сжатая копия (короткая сторона 1440, JPEG
  80, поворот по EXIF вшит) вместо кадра камеры на 2–8 МБ; сбой сжатия —
  уходит исходник. Пикеры не пересжимают (`maxWidth`/`imageQuality` не
  ставь — JPEG пережмётся дважды). Плитки — по `PanelPhoto.thumbUrl` (превью
  сервера), просмотр — `url` с превью подложкой (`thumbUrls`/`thumbUrl` у
  `openPhotoGallery`/`openPhotoViewer`).
- **Пробег по одометру — `OdometerCapture`** (`widgets/odometer_capture.dart`)
  рядом с `VinCapture`, на тех же двух экранах: цифры руками, фото приборки
  обязательно, уходит тем же multipart (`CapturedOdometer`). Пробег заказчика
  исполнителю не показывай. `mileageKm` машины — одометр,
  `customerMileageKm` — со слов продавца; плашку расхождения рисуй только по
  `mileageMismatch` с сервера, порог на клиенте не считай.
- **Готовые отчёты по VIN — только из ответа сервера.** Предложение в форме
  осмотра (`VinReportOffer`) рисуется по `checkVinReports`, купленное — по
  `VinReportPurchase`; не считай на клиенте, что подходит и сколько стоит.
  Свой заказ по этой машине (свои отчёты не продаются) — `VinOwnReportNote`
  по `VinReportCheck.ownOrder` с сервера, а не поиском по своим заказам.
  Проверка тратит лимит (15 VIN в сутки) — зови её только по готовому VIN с
  задержкой, как `NewInspectionScreen._onVinChanged`. Отчёт из пакета —
  `InspectionReportScreen.purchased`: заказа у покупателя нет.
- **Библиотека осмотров — только из ответа сервера.** Что можно прикрепить к
  подбору — `fetchInspectionLibrary` (`GET /orders/{id}/library`), не фильтруй
  и не досчитывай список на клиенте; срок — `InspectionLibraryPage.days`, не
  хардкодь 30. Перед `attachFromLibrary` всегда подтверждение «Машина ещё
  продаётся?» (`pickFromLibrary`): сервер без него ответит 422, а смысл шага —
  не отдать заказчику проданную машину. Голосовые заметки сервер открывает сам
  (`shares_audio`), клиент флаг пока не шлёт.
- **Закрытие подбора — правила с сервера.** Кнопку «Заказчик купил машину»
  рисуй только по `Order.canReportPurchase`, «Изменить покупку» — по
  `OrderAction.changePurchase` (срок — подпись из `purchaseEditableUntil`): сутки после «нет» заказчика, окно перевыбора и
  «есть кандидат с вердиктом» считает сервер. «Да» на сообщение исполнителя —
  обычный `completeSelection` с `purchaseReport.carId`, отдельного вызова нет.
  Лист выбора один (`purchase_sheet.dart`) на три случая — не копируй его.
- **После вердикта отчёт заморожен** (сервер: 403 на любую правку). Завершённый
  осмотр открывается только экраном «Отчёт» — у кандидата подбора
  `InspectionReportScreen.candidate` (`openCandidateReport`) и у заказчика, и
  у исполнителя; у разового осмотра — «Полный отчёт». Рабочая схема
  (`InspectionOverviewScreen`) — только для идущего осмотра. Не возвращай
  «Поправить отчёт» и второй экран отчёта не заводи.
- **Разделы — только через `SectionNav`** (`lib/navigation/section_nav.dart`).
  В корне вопрос о намерении, над ним дом, профиль, раздел из профиля.
  `push` раздела или профиля руками вернёт копии экранов в стеке, а подмена
  корня — «назад», закрывающее приложение (QA 2026-11-05 №2). Экран раздела
  создаёт фабрика `SectionNav`, не `builder` маршрута.
- **Оплата — только через `PaymentFlow`** (`lib/payments/payment_flow.dart`,
  с экрана — `runPayment(context, store.payments, …)`, зависит только от
  `PaymentRepository`). Не открывай `confirmation_url` сам и не зови SDK
  ЮKassa из экранов: способ выбирает сервер (`payment.checkout.method`), итог —
  только `GET /payments/{id}`, не колбэк SDK. Секретов в сборке нет: ключ SDK
  и магазин приходят в `checkout`. Цены (комиссия, отчёт по VIN) — только с
  сервера (`GET /config`, ответ покупки), не хардкодь. В виджет-тестах плагина
  нет — подменяй `PaymentFlow.sdk` и верни `YooKassaSdk()` в `tearDown`.
  Чек об оплате — только `Payment.receipt` с сервера (`GET /payments`,
  экран «Платежи и чеки»): когда он появляется и аннулируется, решает сервер,
  ссылка — страница ФНС, открывается в браузере.
- **«Завершённые» в «Моих» и «Взятых заказах» — страницы с сервера**
  (`OrderStore.myFinished`/`assignedFinished`, `PagedOrders`, `?scope=finished`):
  грузятся при открытии вкладки, подвалом `LoadMore`. `myOrders` и
  `assignedOrders` — только активные (по ним опрос). Правило «завершён»
  считает сервер (`App\Queries\OrderLists`); экран лишь подмешивает
  заказы, закрывшиеся на глазах, — не фильтруй завершённые из активного
  списка как источник.
- **Экран подбора — оболочка** (ревью №16): `OrderDetailScreen` держит шапку,
  опрос, шторки и навигацию; состояние и запросы — `OrderDetailController`
  (`lib/state/`, тестируется без виджетов), разметка — секции
  `lib/screens/order_detail/` (покупка, кандидаты, действия исполнителя,
  отклики). Новое действие — метод контроллера + кнопка в своей секции, не
  ещё один флаг в `State` экрана.
- **Профиль и «Заказы рядом» — тоже оболочки** (ревью №16). Профиль —
  разметка: секции в `lib/screens/profile/` (шапка, «Ваши возможности»,
  данные аккаунта, приложение и сессия), у экрана — загрузки и
  подтверждения выхода и удаления. Лента: когда и с чем звать
  `loadAvailableOrders` («Мало откликов», «Ближе ко мне» с точкой, пропуск
  того же запроса, токен против устаревшего, сброс) — только
  `NearbyFeedController` (`lib/state/`, тесты без виджетов); секции — в
  `lib/screens/nearby_orders/`. Новое правило запроса ленты — в контроллер, не
  в `State` экрана.
- **UI-кит — `widgets/app_ui.dart`**, он только реэкспортирует
  `widgets/ui/` (шапки, поля, чипы, кнопки). Новый общий виджет — туда же.
  Функции без интерфейса — в `lib/util/`: деньги и бюджет — `money.dart`,
  форматтеры и проверки ввода машины — `car_input.dart`; в UI-кит их не
  возвращай.
- **Кнопки действий заказа — только по `Order.actions`** (карта `actions` с
  сервера, ревью №32; `order.can(OrderAction.x)`, геттеры `canCancel` и др. —
  поверх неё). Статус — только для показа (заголовки, тексты, отсчёт), не для
  «можно ли нажать»: правило считает `App\Orders\OrderActions`, и меняется
  оно без сборки. Новое действие — ключ в `OrderAction` (ручное зеркало
  `OrderActions::KEYS`) и правило в `MockOrderRepository.withActions`, не
  проверка статуса в экране. Фейк в тесте, меняющий статус, пропускает заказ
  через `MockOrderRepository.withActions`.
- **Роль на экране заказа — `Order.viewerRole`** (`viewer_role`, ревью №31):
  параметр `viewerIsCustomer` — только подсказка до загрузки и для мока.
  Не выводи роль из вкладки или уведомления, когда заказ уже загружен.
- **«Отказаться» у исполнителя — только по `Order.canRelease`** (и у
  разового осмотра, и у подбора): правило отказа считает сервер. «Закроется
  …» — только по `Order.closesAt` с сервера, срок автоархива на клиенте не
  считай.
- **Сессии — `SessionRepository`** (`GET/DELETE /me/sessions`), не через
  `AuthService`. Имя устройства при входе — `deviceName()`
  (`device_info_plus`, в тестах плагина нет — null); в тестах подменяй
  `AuthService.deviceNameSource`.
- **Доступ к заказам — только с сервера** (`App\Executors\ExecutorAccess`).
  Платен ли заказ и чем исполнитель откликнется — `Order.executorAccess`
  (`respondLocked` — значок «По подписке», кнопка ведёт на тарифы), остаток —
  `CurrentUser.executorAccess` (`/me`), плашка ленты — `availableLocked`
  (`meta.locked`). Не вычисляй платность по городу и не считай остаток пакета
  на клиенте. Резерв (ждущий отклик на платный заказ занимает заказ
  остатка) считает сервер: «всё занято» — `respondReserved`, свободно —
  `ExecutorAccessSummary.available`; отозвать отклик — только по
  `Order.canWithdrawResponse` (`OrderStore.withdrawResponse`), после отклика
  и отзыва на платный заказ лента и `/me` перечитываются.
  Тарифы, покупки и возврат — `ExecutorAccessRepository`
  (`store.executorAccess`), экран — `openExecutorAccess`; цены и сумму
  возврата (`refundAmountNow`) не хардкодь и не досчитывай.
- **Можно ли откликнуться — `Order.canViewerRespond`**, подпись кнопки —
  `Order.respondLabel`, «Ваш отклик» — `hasViewerResponse` (отклик в игре).
  Только в ленте исполнителя: сервер отдаёт ему лишь его отклик. Второй отклик
  сервер отклонит с 422, кроме устаревшего после переноса даты (`outdated`) —
  он оживает той же записью. Не проверяй `responses.isNotEmpty`.
  После отклика `OrderStore` подменяет заказ в ленте ответом сервера, а не
  убирает его.

## Чего в API нет

Кадр 03 `car-storefront-modes.html` рисует то, чего бекенд не отдаёт, и это
заменено, а не реализовано:

- гонорар заказа — `orders.price` заполняется только при принятии отклика, у
  свободного заказа он `null`. Исполнителю сервер отдаёт в `responses` только
  его собственный отклик, поэтому в ленте — «Ваш отклик» либо «предлагаете вы».
  Число откликов — **только `Order.responsesCount`** (`responses_count`), не
  `responses.length`: у исполнителя там максимум один;
- расстояние «Химки · 8 км» — только у осмотра: точка заказа (`Order.lat/lon`,
  чужим огрублена до ~1 км) против `CityLocator.position()`; у подбора координат
  нет, там — `cities.first`;
- фильтры «До 10 км» и «От 12 000 ₽» не перенесены: работают только «Все · N» и
  «Мало откликов» (`responsesCount <= 2`);
- кнопка «Показать на карте» спрятана: настоящей карты нет.

Понятия «режим» в приложении нет — `mode-switch` из макета не переносился.

## Темы

- Цвета — **только** через `context.colors.*`, стили текста — через
  `context.text.*`. Никаких `Color(0x…)` и `Colors.white/black` в экранах: новый
  цвет — новый токен в обеих палитрах `lib/theme/app_colors.dart`.
- Проверяй вёрстку в обеих темах: `withValues(alpha:)` от акцента, подобранный на
  тёмном фоне, на светлом часто читается иначе.
- Встроенные виджеты Material (выбор даты и времени, диалоги, меню вставки)
  берут цвета из `ColorScheme` и `*PickerTheme` в `AppTheme` — схема
  заполнена целиком. Незаданный тон Material выведет из своего фиолетового
  сида; защищает `test/localization_test.dart`.
- Язык закреплён русским: локаль и делегаты — только в
  `lib/l10n/app_locale.dart`. Тест, проверяющий тексты системных виджетов,
  подключает их же.
- **Не создавай стор в `builder` у `MaterialPageRoute`.** При смене темы builder
  вызывается заново, и экран молча получает новый пустой стор.
