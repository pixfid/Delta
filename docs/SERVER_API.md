# API сервера CueSonic: карта для клиента

Источник: исходники `CueSonic/internal/subsonic`, `internal/media`, `internal/store` (коммит `6190d59`).
Сервер написан на Go, хранит каталог в SQLite, аудио готовит через ffmpeg. Клиент использует только
перечисленное в разделе «Что использует Delta».

## Протокол

- Subsonic 1.16.1 + OpenSubsonic: `<адрес><baseUrl>/rest/<метод>`, вариант с `.view` тоже принимается.
- Параметры берутся из query **и** из тела `application/x-www-form-urlencoded`. Delta шлёт API-запросы
  POST-ом, поэтому учётные данные не попадают в URL. Исключение — `stream`: его открывает AVPlayer.
- `f=json` → `{"subsonic-response": {...}}`. JSON сжимается gzip.
- **Ошибки API приходят с HTTP 200**: `status: "failed"`, `error: {code, message}`. Это касается и
  `stream`/`getCoverArt`: вместо медиа вернётся JSON.
- Во время остановки сервер отвечает HTTP 503 текстом.

| Код | Значение | Реакция клиента |
|---|---|---|
| 0 | Общая ошибка, «сервер занят», «Not implemented» | показать текст, дать повторить |
| 10 | Нет обязательного параметра | ошибка клиента |
| 40 | Неверный логин или пароль | вернуть на экран подключения |
| 43 / 44 | Конфликт способов входа / неверный API-ключ | вернуть на экран подключения |
| 50 | Недостаточно прав | показать текст |
| 70 | Не найдено | «больше нет в медиатеке» |

## Аутентификация

1. `u` + `t` + `s`, где `t = md5(пароль + соль)`. Соль выбирает клиент, повторное использование разрешено.
2. `u` + `p` (открыто или `enc:<hex>`).
3. `apiKey` (создаёт администратор), вместе с остальными → 43. Чей ключ, отвечает `tokenInfo` → `{"tokenInfo": {"username"}}`.

Сессий и срока действия нет: токен верен, пока не сменили пароль. Регистрации нет.
`getOpenSubsonicExtensions` отвечает **без входа** — это проверка доступности сервера.

## Модели

| Сущность | Поля, на которые можно опираться |
|---|---|
| Artist | `id`, `name`, `albumCount`, `coverArt?`, `starred?` |
| Album | `id`, `name`, `artist?`, `artistId?`, `coverArt?`, `songCount`, `duration` (с), `created`, `year?`, `genre?`, `starred?` |
| Song | `id`, `title`, `album?`, `albumId?`, `artist?`, `artistId?`, `track?`, `discNumber?`, `duration?`, `coverArt?`, `suffix?`, `starred?`, `replayGain?` (`trackGain`, `albumGain` в дБ, `trackPeak`, `albumPeak`) |
| Playlist | `id`, `name`, `owner`, `public`, `songCount`, `duration`, `coverArt?` |
| PlayQueue | `current?`, `position` (мс), `changed`, `changedBy`, `entry[]` |

Пустые поля в JSON отсутствуют (`omitempty`), включая сами массивы. `suffix` описывает **то, что отдаст `stream`
без перекодирования**, а не исходный файл: DSD и дорожки CUE из APE/WavPack приходят как `flac`.

## Методы каталога

| Метод | Параметры | Порядок и ограничения |
|---|---|---|
| `getArtists` | — | Все исполнители альбомов одним ответом, по буквам. Пагинации нет |
| `getArtist` | `id` | Альбомы по году, затем названию |
| `getAlbum` | `id` | Треки по диску и номеру |
| `getAlbumList2` | `type`, `size` ≤ 500, `offset`, `genre` | `newest`, `random`, `alphabeticalByName`, `alphabeticalByArtist`, `byYear` (+`fromYear`,`toYear`; наоборот = по убыванию), `byGenre`, `starred`, `highest`, `frequent`, `recent` |
| `search3` | `query`, `artist/album/song` × `Count` ≤ 500 / `Offset` | Подстрока без учёта регистра, индекс FTS5 от 3 символов. Пустой запрос перечисляет каталог, **треки — по id** |
| `getTopSongs` | `artist` (имя), `count` | По прослушиваниям на этом сервере |
| `getGenres` | — | `value`, `songCount`, `albumCount` |
| `getRandomSongs` | `size` ≤ 500, `genre`, годы | — |
| `getPlaylists` / `getPlaylist` | `id` | Свои и публичные; список треков целиком |
| `getStarred2` | — | Исполнители, альбомы, треки, новые первыми |

## Действия пользователя

| Метод | Назначение |
|---|---|
| `star` / `unstar` | `id`, `albumId`, `artistId` |
| `createPlaylist` | `name`, `songId` × N; возвращает плейлист |
| `updatePlaylist` | `playlistId`, `name`, `songIdToAdd` × N, `songIndexToRemove` × N (номера в видимом списке). Только владелец, иначе ошибка 50 |
| `deletePlaylist` | `id`. Только владелец |
| `getUser` | `username`; `adminRole` решает, показывать ли добавление станций и подкастов |
| `createInternetRadioStation` / `deleteInternetRadioStation` | `streamUrl`, `name` (в CueSonic можно не указывать: сервер возьмёт у станции) / `id`. Только администратор |
| `createPodcastChannel` / `deletePodcastChannel` | `url` / `id`. Только администратор; сервер сразу читает ленту и нечитаемую не добавляет |
| `scrobble` | `submission=false` — «сейчас играет»; `true` — засчитать. Без него `recent` и `frequent` пусты |
| `savePlayQueue` / `getPlayQueue` | Одна очередь на пользователя, позиция в мс. Пустой список очищает |

## Аудио: `stream`

`id`, `format` (`raw`, `flac`, `opus`, `mp3`), `maxBitRate` (округляется вниз до 64…320), `timeOffset`, `to`.

- Без параметров — исходный файл, если его кодек в `stream.passthrough` (flac, mp3, aac, alac, vorbis, opus), иначе FLAC.
- `format=flac` — всегда FLAC. `format=mp3&maxBitRate=N` — MP3; уже подходящий MP3 отдаётся как есть.
- MIME: `audio/flac`, `audio/mpeg`, `audio/mp4`, `audio/aac`, `audio/ogg`.

**Range**

| Случай | Поведение |
|---|---|
| Исходный или закешированный файл | Полная поддержка, `Content-Length`, 206 |
| CUE/DSD → FLAC, первый запрос | Полная: размер известен заранее, данные пишутся по ходу |
| Перекодирование (MP3/Opus), первый запрос с `bytes=0-` | Поток без длины, `Accept-Ranges: none` |
| То же, другой Range или HEAD | Ждёт готовый файл |

AVPlayer начинает с `Range: bytes=0-1`, то есть попадает в последнюю строку: перемотка работает сразу, но самый
первый трек в сжатом качестве стартует после его конвертации. Следующий трек альбома сервер готовит сам.

**Кеш сервера**: готовое аудио (LRU, 10 ГБ, 30 дней), миниатюры 128, 256, 384, 600, 1000, 2000 px (размер округляется вверх, 1 ГБ).

**Бесшовность**: сервер режет CUE с точностью до сэмпла. Нестандартный `to=<id>` склеивает соседние дорожки одного образа.

## Обложки: `getCoverArt`

`id` — значение `coverArt` как есть, `size` — px. Идентификатор содержит хеш источника и меняется вместе с картинкой,
поэтому кеш клиента не нуждается в сроке годности. ETag и `max-age` в год.

## Что использует Delta

`getOpenSubsonicExtensions`, `ping`, `getArtists`, `getArtist`, `getAlbum`, `getAlbumList2`, `search3`, `getTopSongs`, `getRandomSongs`,
`getGenres`, `getPlaylists`, `getPlaylist`, `createPlaylist`, `updatePlaylist`, `deletePlaylist`, `getUser`, `tokenInfo`, `getStarred2`, `star`, `unstar`, `scrobble`, `savePlayQueue`,
`getPlayQueue`, `getCoverArt`, `stream`, `getInternetRadioStations`, `createInternetRadioStation`, `deleteInternetRadioStation`, `getPodcasts`, `createPodcastChannel`, `deletePodcastChannel`.

Сознательно не используются: оценки, закладки, тексты, `/api/*`, кроме `radio/<id>/now` (вне задания).

## Радио и подкасты

- Станция: `stream?id=ir-<id>`. Сервер ретранслирует поток: без длины, без `Range`, конец потока значит обрыв. AVPlayer иногда отвергает первый ответ (-12939) и принимает следующий, поэтому Delta делает две повторные попытки.
- Что звучит на станции: `GET /api/radio/<id>/now` → `{"title"}`. Название известно серверу, только пока поток идёт через него. Delta спрашивает через секунду после начала и дальше каждые 10 с, на паузе не спрашивает. Метод принимает только GET, поэтому токен передаётся в адресе, как у `stream`. На ответ 404 (старый сервер) опрос прекращается.
- Выпуск: `stream?id=pe-<id>`. `Range` работает; первый запрос запускает загрузку выпуска на сервер, поэтому следующий выпуск заранее не открывается. По той же причине выпуск, загруженный на iPhone, остаётся и на диске сервера. `duration` часто нет, пока выпуск не скачан: её сообщает плеер.
- `format` и `maxBitRate` на них не действуют. В `scrobble`, `star` и `savePlayQueue` они не передаются.

## С потерями или без

`suffix` не отвечает: в `m4a` бывает ALAC и AAC, а WMA и APE объявлены как `flac`, которым их отдают. Порядок в `SongDTO.isLossless`:
`codec` (новый сервер передаёт его всегда, старый не у всех треков), `bitDepth` больше нуля, битрейт не меньше байта на отсчёт (PCM и DSD), расширение сжатого формата. Иначе неизвестно.

## Ограничения и решения на клиенте

| Ограничение | Решение |
|---|---|
| Нет сортировки всех треков: `search3("")` отдаёт их по id-хешу | Раздел «Треки» листает альбомы в нужном порядке и подгружает их треки по мере прокрутки |
| Нет списка недавних треков, только альбомы (`recent`) | История последних треков хранится на устройстве |
| `getArtists` без пагинации | Ответ разбирается вне главного потока в компактную модель |
| AVPlayer не читает Vorbis/Opus/MKA/WMA | Для незнакомого `suffix` сразу запрашивается `format=flac`; при ошибке декодирования — попытка с FLAC, затем с MP3 |
| На сервере без `-frame_size 4096` FLAC из Dolby TrueHD (`.mka`, `.thd`, `.mlp`) и TTA не играет: блоки по 40 и 50155 отсчётов, декодер Apple принимает 192–32768 | Запрашивается FLAC; если он не читается, приложение берёт MP3 320 |
| Ссылка на поток содержит токен: AVPlayer не умеет POST | Приложение ссылку не пишет в журнал и не хранит; системный журнал iOS при обрыве может её показать. Поэтому вне локальной сети нужен HTTPS |
| Поиск исполнителей видит только исполнителей альбомов | Участники сборников находятся через треки |

## Предложения для сервера (совместимые, не внесены)

1. `search3`: необязательный `songSort=title|artist|created` — настоящий плоский список треков.
2. `getArtists`: необязательные `size` и `offset`.
3. `getRecentSongs`: последние прослушанные треки из таблицы `plays`, чтобы история была общей для устройств.
4. Кодирование во FLAC с `-frame_size 4096`, чтобы TrueHD и TTA играли без потерь. Внесено в код CueSonic 23.12.2026; ключ кеша новый, чистить кеш не нужно.
