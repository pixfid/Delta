<div align="center">

<img src="docs/images/icon.png" width="112" alt="Иконка Delta">

# Delta

**Музыкальный плеер для iPhone, который играет вашу библиотеку с сервера CueSonic**

*A native iPhone player for a self-hosted CueSonic (Subsonic API) music library*

![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0A5C9E) ![Swift 6](https://img.shields.io/badge/Swift-6-0A5C9E) ![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-0A5C9E) ![Зависимостей нет](https://img.shields.io/badge/%D0%B7%D0%B0%D0%B2%D0%B8%D1%81%D0%B8%D0%BC%D0%BE%D1%81%D1%82%D0%B8-%D0%BD%D0%B5%D1%82-0A5C9E)

<img src="docs/images/home.jpg" width="31%" alt="Главная: продолжить с того же места и недавно звучавшие треки"> <img src="docs/images/player.jpg" width="31%" alt="Плеер: обложка во всю ширину и шкала вместо ползунка"> <img src="docs/images/radio.jpg" width="31%" alt="Радио: название трека, кодек и битрейт потока">

</div>

Обложка от края до края, под ней шкала тюнера: риски едут под неподвижной стрелкой, и по ним же перематывают. Цвет стрелки берётся из обложки. Углы прямые, стекла и теней нет.

Приложение написано на Swift 6 и SwiftUI со строгой проверкой параллелизма, звук играет AVFoundation. Интерфейс на русском и английском.

## Возможности

**Звук**
- Исходное качество или MP3 320/192/128 кбит/с, отдельно для Wi‑Fi и мобильной сети. Формат, который iPhone не читает, сервер отдаёт как FLAC.
- Пометка Lossless или Lossy говорит о том, что играет на самом деле, а не о том, что лежит на сервере.
- Фоновое воспроизведение, экран блокировки, Пункт управления, кнопки наушников, AirPlay.
- После обрыва связи музыка продолжается с того же места.
- Очередь: добавить следующим или в конец, переставить, убрать, вперемешку, повтор. Она и позиция сохраняются на устройстве и на сервере.

**Медиатека**
- Альбомы, исполнители, треки, плейлисты, избранное, радио и подкасты листаются свайпом. Порядок разделов настраивается, лишние можно скрыть.
- Поиск по части названия. Пять последних открытых результатов остаются под рукой.
- Плейлисты: создать (потянуть список вниз), добавить треки поиском или из меню по долгому нажатию.
- Если исполнителей у трека несколько, каждый открывается отдельно.

**Радио и подкасты**
- Название трека в эфире, кодек и битрейт потока.
- Станции переключаются кнопками «назад» и «вперёд», после обрыва эфир подключается снова.

**Доступность**
- VoiceOver, крупный текст, «Уменьшение движения», светлая и тёмная темы.

<div align="center">

<img src="docs/images/albums.jpg" width="24%" alt="Список альбомов"> <img src="docs/images/album.jpg" width="24%" alt="Страница альбома"> <img src="docs/images/search.jpg" width="24%" alt="Поиск"> <img src="docs/images/player-dark.jpg" width="24%" alt="Плеер в тёмной теме">

</div>

## Что нужно

- iPhone с iOS 17 или новее.
- Сервер CueSonic. Он говорит на языке Subsonic и OpenSubsonic, но с другими серверами Delta не проверялась.
- Пометка Lossless/Lossy для WMA и APE появится, если сервер передаёт `codec` у каждого трека. Dolby TrueHD и TTA играют без потерь, если сервер кодирует FLAC блоками по 4096; иначе приложение берёт MP3 320.

## Чего нет

Удаления и переименования плейлистов, удаления и перестановки треков в них, текстов песен, выравнивания громкости (ReplayGain), входа по API-ключу, загрузки для офлайна. Менять можно только свои плейлисты. Станции и подкасты добавляются в веб-интерфейсе CueSonic.

## Сборка

Нужны Xcode с SDK iOS 17+ и [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Проект `Delta.xcodeproj` создаётся из `project.yml`; после добавления или удаления файлов запустите `xcodegen`.

```bash
open Delta.xcodeproj
```

Для запуска на своём iPhone выберите команду в Signing & Capabilities.

### IPA

```bash
Tools/build-ipa.sh
```

Получится `build/ipa/Delta.ipa` без подписи: её добавит программа установки (Sideloadly, AltStore). Подписанная сборка:

```bash
TEAM_ID=ABCDE12345 Tools/build-ipa.sh
```

`METHOD` задаёт назначение: `debugging` (по умолчанию), `release-testing`, `app-store-connect`, `enterprise`. `BUILD_NUMBER` меняет номер сборки. При подписи Xcode может создать сертификат и профиль в вашей учётной записи Apple. Скрипт ничего не загружает в App Store.

## Тесты

```bash
xcodebuild -project Delta.xcodeproj -scheme Delta -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Тесты с настоящим сервером пропускаются, пока не задан адрес. Берите отдельного тестового пользователя: они меняют его избранное, очередь и историю.

```bash
TEST_RUNNER_DELTA_SERVER=127.0.0.1:4533 TEST_RUNNER_DELTA_USER=test TEST_RUNNER_DELTA_PASSWORD=… xcodebuild -project Delta.xcodeproj -scheme Delta -destination 'platform=iOS Simulator,name=iPhone 17' test
```

## Переводы и инструменты

- Переводы лежат в `Delta/Resources/Localizable.xcstrings`, их удобно править в Xcode.
- `Tools/make-icon.swift` рисует иконку.
- `Tools/build-ipa.sh` собирает IPA.

## Безопасность

Пароль не сохраняется: в Keychain лежат токен и соль. По HTTP их и музыку видно в сети, поэтому вне локальной сети включите на сервере HTTPS; о незащищённом адресе приложение предупреждает.

## Документы

[Архитектура и замеры](docs/ARCHITECTURE.md) · [Дизайн](docs/DESIGN.md) · [API сервера](docs/SERVER_API.md)

## Лицензия

[MIT](LICENSE). Обложки на скриншотах принадлежат их правообладателям.
