# ЖЕСТЬ · ZHEST

**Восьмибитный синтезатор в консервной банке для REAPER.** Работает три минуты. Две, если минуту думать, что сыграть.

[Поиграть в браузере](https://zhest.patch-34.chatgpt.site/) · [Скачать 1.2.4](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/downloads/ZHEST_1.2.4.zip) · [ReaPack](#reapack) · [English](README.md)

<a href="https://zhest.patch-34.chatgpt.site/"><img src="media/board.png" width="680" alt="Жесть в корпусе «Плата». Маленькая жёлтая кнопка возвращает заряд."></a>

Батарейка садится даже в тишине. Ниже 30% ноты плывут. На нуле банка замолкает, а маленькая кнопка начинает мигать. Нажми её в любой момент, чтобы вернуть 100%. Если успеешь до отключения, зажатая нота плавно вернётся в строй. Если опоздаешь, сыграй ноту заново.

**Отключить разряд нельзя.** У каждой банки свой заряд, который сохраняется вместе с проектом. При офлайн-рендере батарейка тоже садится.

## Первая помощь

- Зажми **красную кнопку**. Мелодия съедет на октаву вниз и начнёт икать. Записать сбой можно колесом модуляции (CC1) или автоматизацией **Manual glitch**.
- На плате верхняя кнопка меняет волну, нижняя левая — перебор, правая — разрядность. Большая ручка регулирует громкость, маленькая — длину хвоста.
- Нажми на отогнутый угол и щёлкай по названию рядом с **CASE**. Крышки меняются, звук остаётся прежним. А вот кнопку перезагрузки придётся искать заново.

<p><img src="media/radio.png" width="48%" alt="Радио. Кнопка перезагрузки справа от шкалы."> <img src="media/tape.png" width="48%" alt="Кассета. Кнопка перезагрузки под красной."></p>

## ReaPack

1. Если уже ставил Bitreed из репозитория Patch34, выбери **Extensions → ReaPack → Synchronize packages**. Иначе установи [ReaPack](https://reapack.com/) и вставь ссылку в **Extensions → ReaPack → Import repositories**.

   ```text
   https://raw.githubusercontent.com/patch-34/patch34-reapack/main/index.xml
   ```

2. В **Browse packages** найди **ZHEST**, выбери **Install** и нажми **Apply**. Вместе с синтом установятся все три корпуса.
3. Перезапусти REAPER, найди **ZHEST (Battery)** в списке FX и сыграй что-нибудь по MIDI.

## Установка вручную

Распакуй [ZHEST 1.2.4](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/downloads/ZHEST_1.2.4.zip). В REAPER выбери **Options → Show REAPER resource path in explorer/finder**. Скопируй папку `ZHEST` целиком в `Effects` и перезапусти REAPER.

Выбери один способ установки. Если уже используешь ручную версию в проекте, сохрани её путь. Перед переездом на ReaPack сделай копию проекта.

## Два опыта

В **Sprat** играет ансамбль из пяти банок. В **Low Battery** банка одна, и у неё осталось 9%. Нажми Play и попробуй спасти последнюю ноту. Чтобы записать момент перезагрузки, запиши выход дорожки вживую.

| Установка | Sprat | Low Battery |
| --- | --- | --- |
| ReaPack | [Sprat.RPP](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/ReaPack_Demos/Sprat.RPP) | [Low_Battery.RPP](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/ReaPack_Demos/Low_Battery.RPP) |
| Вручную | [Sprat.RPP](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/Manual_Demos/Sprat.RPP) | [Low_Battery.RPP](https://github.com/patch-34/patch34-reapack/raw/zhest/Instruments/ZHEST/Manual_Demos/Low_Battery.RPP) |

У этих версий разные пути к инструменту. В ZIP лежат проекты для ручной установки.

[Руководство](Guides/Guide_RU.txt) · [English guide](Guides/Guide_EN.txt) · [Patch34](https://github.com/patch-34)
