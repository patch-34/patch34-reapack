# Patch34 Scripts

[English](README.md) · **Русский**

Lua-скрипты ReaScript и JSFX для REAPER: редактирование аудио, автоматизация рабочих процессов, навигация по проектам и эксперименты со звуком.

## О проекте

**Patch34 Scripts** — коллекция Lua-скриптов ReaScript и эффектов JSFX для REAPER, которую разрабатывает саунд-дизайнер Aleksei Vorobev.

Коллекция включает инструменты для редактирования аудио, навигации по временной шкале, организации проектов, автоматизации рабочих операций и экспериментального звукового дизайна.

Каждый инструмент разработан как самостоятельная утилита с конкретным назначением, понятным управлением и возможностью использования в повседневной работе с REAPER.

**Автор:** [Aleksei Vorobev / Patch34](https://github.com/patch-34)

## Подключение каталога

1. Установите [ReaPack](https://reapack.com/) в REAPER.
2. Откройте **Extensions → ReaPack → Import repositories…** и добавьте адрес:

   `https://raw.githubusercontent.com/patch-34/patch34-reapack/main/index.xml`

3. Откройте **Extensions → ReaPack → Browse packages** и выберите нужный скрипт или JSFX.
4. Установите выбранные пакеты и выполните синхронизацию. Дальнейшие обновления устанавливаются через тот же интерфейс.

## Состав каталога

В каталоге `Scripts/` размещены Delete Nearest Marker to Cursor, Duplicate Selected Items to Next Measure, Play 2s Before Next Marker or Region, Find and Recolor Glued Items, REAPER Timeline Screensaver, Region Time Counter Mini, Region Time Counter, ReaNotepad и Podcast HTML/DOCX Script Viewer.

[Focus Blanket](https://github.com/patch-34/focus-blanket/blob/main/README_RU.md) доступен в виде четырёх отдельных пакетов. **Focus Blanket** оставляет однотонный фон. Для анимации выбери **Focus Blanket - Rain**, **Focus Blanket - Sea** или **Focus Blanket - Fireflies**. Каждый вариант устанавливается отдельно.

[patch34 Pre/Post](https://github.com/patch-34/pre-post/blob/main/README.ru.md) показывает форму волны и громкость до и после одного эффекта или всей цепочки FX. Можно сравнить два прохода зацикленного фрагмента. После установки запусти скрипт из списка действий Main.

Каталог `Effects/` содержит Raw Six — шестиголосный генератор JSFX. В состав пакета входит шаблон трека, устанавливаемый вместе с эффектом.

[Bitreed Quartet — Pocket Garden](https://github.com/patch-34/bitreed-pocket-garden) — четыре инструмента JSFX (Synth, Bass, Keys, Drums), заводские пресеты, сэмплы ударных и скрипт регистрации.

[ZHEST (Battery)](https://github.com/patch-34/zhest) — восьмибитный синтезатор JSFX в консервной банке. В комплекте три крышки и батарейка на три минуты игры. В паузах заряд сохраняется. [Поиграть в браузере](https://zhest.patch-34.chatgpt.site/).

[You can say everything](https://github.com/patch-34/you-can-say-everything/blob/main/README_RU.md) поддакивает в наушники во время записи. Используй обычную цепочку FX дорожки и **Record: input**. Плагин работает без скриптов. [Папку Developers → Patch34](https://github.com/patch-34/you-can-say-everything/blob/main/README_RU.md#установка) можно добавить по желанию.

Инструкции по использованию и сведения о лицензии каждого инструмента приведены в его репозитории.

## Публикация обновлений

Файл `index.xml` генерируется автоматически сценарием `.github/workflows/reapack.yml` после отправки изменений в ветку `main`. Не редактируйте индекс вручную. После обновления пакетов проверьте выполнение GitHub Actions и наличие нужных версий в сформированном индексе.
