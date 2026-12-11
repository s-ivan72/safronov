# Подписи на карте (Android): расследование, v0.2.2

Симптом: на эмуляторе Android (x86_64, SwiftShader) нет ни одной подписи — ни городов/рек из подложки,
ни подписей наших точек (солонцы/рыбалка), хотя кружки точек рисуются. В веб-рендере (maplibre-gl js)
тот же стиль и те же шрифты показывают подписи.

Проверено и исключено:
- Шрифты (PBF) не сжаты gzip: начинаются с 0a .. "Sans Regular" — валидный protobuf.
- Имена font stack совпадают с папками (NotoSansRegular/Medium/Italic), все 256 диапазонов на месте.
- Шрифты с сервера (сборка с --dart-define=GLYPHS_REMOTE=true, protomaps basemaps-assets): подписей
  тоже нет (скрин 30a) → дело не в file:// и не в наших PBF.
- text-field (coalesce name:ru/name) и фильтры в вебе работают.

Причина (по данным апстрима): известный баг MapLibre Native >= 11.8 с OpenGL на эмуляторе
(SwiftShader): шейдеры символов рисуют прозрачные пиксели. maplibre-native issue #3648,
исправление PR #4625 (на 2026-12-11 не влито). У нас MapLibre Android 13.7.1 — версия с этим багом.
На реальных GPU (телефоны) подписи рисуются нормально.

Проверка обходного пути: сборка с Vulkan-рендером (`--android-project-arg=maplibre_gl.renderer=vulkan`)
на эмуляторе с `-feature Vulkan` — см. скрин 30_labels_vulkan.png.

Для BlueStacks: там рендер через видеокарту ПК (не SwiftShader), поэтому баг, скорее всего, не
проявится, но это НЕ проверено, пока Иван не пришлёт скриншот. Вариант на будущее:
`maplibre_gl.renderer=auto` (Vulkan, где есть, иначе OpenGL; +~10 МБ).
