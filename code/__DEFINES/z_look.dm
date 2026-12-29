// Обзор через несколько Z-уровней. Все настройки здесь.

/// Радиус (в тайлах от открытого тайла) на втором уровне. Первый уровень не ограничен.
#define Z_LOOK_RADIUS_SECOND 3
/// Меньше этого радиус не становится. Каждый уровень после второго отнимает 1 тайл.
#define Z_LOOK_RADIUS_MIN 1

/// Сила размытия на втором уровне при PER = Z_LOOK_BLUR_PER_BASELINE.
#define Z_LOOK_BLUR_BASE 2
/// Прибавка размытия за каждый уровень после второго.
#define Z_LOOK_BLUR_PER_LEVEL 1
/// PER, при котором нет ни бонуса, ни штрафа.
#define Z_LOOK_BLUR_PER_BASELINE 10
/// Насколько одна единица PER меняет размытие.
#define Z_LOOK_BLUR_PER_POINT 0.4
/// Потолок размытия.
#define Z_LOOK_BLUR_MAX 6

/// Пауза между шагами колесом, в децисекундах.
#define Z_LOOK_STEP_COOLDOWN 3
