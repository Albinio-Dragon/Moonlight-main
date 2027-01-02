// Обзор через несколько Z-уровней: Shift+F / Shift+ПКМ, затем Shift+колесо.

/// Типы тайлов для обзора.
#define Z_LOOK_HOLE 0 // опенспейс: взгляд идёт свободно
#define Z_LOOK_FLOOR 1 // пол или крыша: тратит радиус
#define Z_LOOK_WINDOW 2 // окно: виден и открывает то, что за ним
#define Z_LOOK_WALL 3 // стена: виден сам, дальше ничего

/mob/living
	/// Уровень обзора: больше 0 - вверх, меньше 0 - вниз, 0 - не смотрим.
	var/z_look_depth = 0
	/// Тайл, на котором сейчас стоит камера.
	var/turf/z_look_eye
	/// Клиент, которому выданы затемняющие картинки.
	var/client/z_look_client
	var/list/z_look_images
	/// Текущая сила размытия.
	var/z_look_blur = 0
	var/z_look_next_step = 0

/// Настоящий мульти-Z опенспейс (дырка/небо), а не обычный пол/крыша.
/proc/is_z_look_openspace(turf/T)
	return istype(T, /turf/open/transparent/openspace)

/proc/get_z_look_kind(turf/T)
	if(is_z_look_openspace(T))
		return Z_LOOK_HOLE
	if(is_z_look_blocking(T))
		return Z_LOOK_WALL
	// Оконные турфы - это прозрачные стены, стеклянные окна - объект на полу.
	if(isclosedturf(T) || (locate(/obj/structure/roguewindow) in T))
		return Z_LOOK_WINDOW
	return Z_LOOK_FLOOR

/// Переносит камеру на тайл и применяет ограничения для этой глубины.
/mob/living/proc/set_z_look(turf/eye, depth)
	z_look_eye = eye
	z_look_depth = depth
	reset_perspective(eye)
	update_cone_show()
	update_z_look_mask()
	update_z_look_blur()

/// Шаг колесом: step = 1 вверх, -1 вниз.
/mob/living/proc/step_z_look(step)
	if(!client || !z_look_depth || !z_look_eye || client.eye != z_look_eye)
		return
	if(world.time < z_look_next_step || incapacitated(ignore_restraints = TRUE))
		return
	z_look_next_step = world.time + Z_LOOK_STEP_COOLDOWN

	var/new_depth = z_look_depth + step
	if(!new_depth)
		stop_looking()
		return

	var/turf/next = get_step_multiz(z_look_eye, step > 0 ? UP : DOWN)
	if(abs(new_depth) > abs(z_look_depth)) // удаляемся от себя
		var/blocked
		if(step > 0)
			blocked = !next || !istransparentturf(next)
		else
			blocked = !next || !istransparentturf(z_look_eye)
		if(blocked)
			to_chat(src, span_warning("I can't see any further."))
			return
	if(!next)
		return
	set_z_look(next, new_depth)

/// Радиус от края дырки для крыши на высоте height уровней над (под) игроком.
/// 1 Z: 3, 2 Z: 2, 3 Z+: 1.
/mob/living/proc/get_z_look_radius(height)
	return max(Z_LOOK_RADIUS_MIN, Z_LOOK_RADIUS_SECOND - (height - 1))

/mob/living/proc/get_z_look_blur()
	var/levels = abs(z_look_depth)
	if(levels < 2)
		return 0
	var/blur = Z_LOOK_BLUR_BASE + (levels - 2) * Z_LOOK_BLUR_PER_LEVEL
	blur -= (STAPER - Z_LOOK_BLUR_PER_BASELINE) * Z_LOOK_BLUR_PER_POINT
	return clamp(blur, 0, Z_LOOK_BLUR_MAX)

/mob/living/proc/clear_z_look_mask()
	if(z_look_client && length(z_look_images))
		z_look_client.images -= z_look_images
	z_look_images = null
	z_look_client = null

/// Не загораживает ли тайл прямой взгляд.
/proc/is_z_look_blocking(turf/T)
	if(T.opacity)
		return TRUE
	for(var/atom/movable/thing as anything in T)
		if(thing.opacity)
			return TRUE
	return FALSE

/// Луч от камеры (origin) до target по её уровню. Проверяются все тайлы, которые пересекает
/// отрезок между центрами. Стена на пути закрывает сразу. Пол (не опенспейс) закрывает взгляд
/// после max_floors тайлов: считаются шаги по длинной оси луча, чтобы диагональ,
/// задевающая углы, не тратила лимит вдвое быстрее. Цель тоже входит в счёт.
/proc/has_z_look_line(turf/origin, turf/target, max_floors)
	var/total_x = abs(target.x - origin.x)
	var/total_y = abs(target.y - origin.y)
	var/step_x = target.x > origin.x ? 1 : -1
	var/step_y = target.y > origin.y ? 1 : -1
	var/done_x = 0
	var/done_y = 0
	var/x = origin.x
	var/y = origin.y
	var/floors = 0
	var/last_floor
	while(done_x < total_x || done_y < total_y)
		var/side = (1 + 2 * done_x) * total_y - (1 + 2 * done_y) * total_x
		if(side <= 0) // при side == 0 отрезок идёт ровно через угол: шагаем по обеим осям
			x += step_x
			done_x++
		if(side >= 0)
			y += step_y
			done_y++
		var/turf/between = locate(x, y, origin.z)
		if(!between)
			return FALSE
		if(between != target && is_z_look_blocking(between))
			return FALSE
		if(is_z_look_openspace(between))
			continue
		var/along = total_x >= total_y ? x : y
		if(along != last_floor)
			last_floor = along
			floors++
			if(floors > max_floors)
				return FALSE
	return TRUE

/// Видна ли крыша: лежит ли она в radius тайлах по прямой от дырки, в которую камера (eye)
/// смотрит напрямую, не перелетая ни одного пола. Так вдоль краёв получается ровная полоса,
/// а щели за домом и их берега остаются скрыты. По диагонали - только соседний тайл (уголки).
/mob/living/proc/is_z_look_roof_seen(turf/eye, turf/roof, radius)
	for(var/dir in GLOB.alldirs)
		var/turf/cur = roof
		for(var/i in 1 to radius)
			cur = get_step(cur, dir)
			if(!cur)
				break
			var/kind = get_z_look_kind(cur)
			if(kind == Z_LOOK_HOLE)
				if(has_z_look_line(eye, cur, 0))
					return TRUE
				break
			if(kind == Z_LOOK_WALL || (dir & (dir - 1)))
				break
	return FALSE

/// Что игрок видит на своём уровне обычным взглядом BYOND, ключи "x,y".
/mob/living/proc/get_z_look_own_view(view_range)
	var/list/seen_keys = list()
	var/turf/center = locate(z_look_eye.x, z_look_eye.y, z)
	if(!center)
		return seen_keys
	FOR_DVIEW(var/turf/seen, view_range, center, 0)
		seen_keys["[seen.x],[seen.y]"] = TRUE
	FOR_DVIEW_END
	return seen_keys

/// Что открывают окна на уровне eye, ключи "x,y". Окно должно стоять у дырки, в которую
/// камера смотрит напрямую, а при взгляде вниз (depth_below > 0) - у открытого сверху тайла. За окном открывается полоса шириной в 3 тайла:
///   W O
///   O O   (слева фасад: стена, окно, стена; справа то, что за ним)
///   W O
/// Глубина полосы = radius - 1, само окно считается первым тайлом радиуса.
/mob/living/proc/get_z_look_window_view(turf/eye, radius, search_range, depth_below = 0)
	var/list/seen_keys = list()
	for(var/turf/window as anything in RANGE_TURFS(search_range, eye))
		if(get_z_look_kind(window) != Z_LOOK_WINDOW)
			continue
		// Внизу окно учитывается только под полом (это его крыша). Под открытым небом - обычный тайл.
		if(depth_below && is_z_look_open_above(window, depth_below))
			continue
		for(var/dir in GLOB.cardinals) // dir - направление внутрь, от дырки
			var/turf/outside = get_step(window, turn(dir, 180))
			if(!outside)
				continue
			if(depth_below)
				if(!is_z_look_open_above(outside, depth_below))
					continue
			else if(!is_z_look_openspace(outside) || !has_z_look_line(eye, outside, 0))
				continue
			seen_keys["[window.x],[window.y]"] = TRUE
			var/turf/behind = window
			for(var/i in 1 to radius - 1)
				behind = get_step(behind, dir)
				if(!behind)
					break
				for(var/turf/part as anything in list(behind, get_step(behind, turn(dir, 90)), get_step(behind, turn(dir, -90))))
					if(part)
						seen_keys["[part.x],[part.y]"] = TRUE
				if(get_z_look_kind(behind) == Z_LOOK_WALL)
					break
	return seen_keys

/// Взгляд вниз: открыт ли тайл сверху, то есть опенспейс на всех height уровнях над ним.
/mob/living/proc/is_z_look_open_above(turf/target, height)
	return is_z_look_open_column(locate(target.x, target.y, z), height)

/// Взгляд вниз, тайл под полом: виден, если он в radius тайлах по прямой от открытого сверху.
/// Стена обрывает полосу, по диагонали - только соседний тайл.
/mob/living/proc/is_z_look_under_floor_seen(turf/target, height, radius)
	for(var/dir in GLOB.alldirs)
		var/turf/cur = target
		for(var/i in 1 to radius)
			cur = get_step(cur, dir)
			if(!cur)
				break
			if(is_z_look_open_above(cur, height))
				return TRUE
			if(get_z_look_kind(cur) == Z_LOOK_WALL || (dir & (dir - 1)))
				break
	return FALSE

/// Открыт ли столбец сверху донизу: height тайлов опенспейса начиная с top.
/mob/living/proc/is_z_look_open_column(turf/top, height)
	var/turf/cur = top
	for(var/i in 1 to height)
		if(!cur || !is_z_look_openspace(cur))
			return FALSE
		if(i < height)
			cur = get_step_multiz(cur, DOWN)
	return TRUE

/// Вся чернота одной картинкой: плитки сначала складываются вместе (KEEP_TOGETHER) и только
/// потом масштабируются под экран, поэтому на стыках ничего не просвечивает.
/mob/living/proc/make_z_look_darkness(list/hidden)
	var/image/darkness = image(null, z_look_eye)
	darkness.plane = ABOVE_LIGHTING_PLANE // выше освещения, не размывается вместе с миром
	darkness.layer = 100
	darkness.appearance_flags = KEEP_TOGETHER | RESET_COLOR | RESET_ALPHA | RESET_TRANSFORM
	darkness.mouse_opacity = MOUSE_OPACITY_TRANSPARENT
	for(var/turf/target as anything in hidden)
		var/mutable_appearance/part = mutable_appearance('icons/turf/floors.dmi', "grey")
		part.color = "#000000"
		part.pixel_x = (target.x - z_look_eye.x) * world.icon_size
		part.pixel_y = (target.y - z_look_eye.y) * world.icon_size
		darkness.overlays += part
	return darkness

/// Почти прозрачная плитка над скрытым тайлом: перехватывает клики и наведение.
/mob/living/proc/make_z_look_blocker(turf/target)
	var/image/blocker = image('icons/turf/floors.dmi', target, "grey")
	blocker.color = "#000000"
	blocker.alpha = 1
	blocker.plane = ABOVE_LIGHTING_PLANE
	blocker.layer = 101
	blocker.appearance_flags = RESET_COLOR | RESET_ALPHA | RESET_TRANSFORM
	blocker.mouse_opacity = MOUSE_OPACITY_OPAQUE
	return blocker

/// Накладывает маску. Каждый столбец экрана судится по своей поверхности -
/// первому сверху тайлу, который не опенспейс, считая от уровня камеры:
/// - крыша на высоте h: полоса вдоль краёв на ЕЁ уровне, ширина = радиус этой высоты;
/// Взгляд вниз: открытое сверху видно всегда, под полом действует правило глубины.
/// - земля: всё, что игрок видит снизу, плюс то, до чего доходит луч на всех уровнях
///   над ней (пол закрывает взгляд через радиус уровня).
/// Поэтому крыша выглядит одинаково, с какой бы высоты на неё ни смотрела камера.
/mob/living/proc/update_z_look_mask()
	clear_z_look_mask()

	if(!z_look_depth || !client || !z_look_eye)
		return

	var/list/view_size = getviewsize(client.view)
	var/half_x = round(view_size[1] / 2) + 1
	var/half_y = round(view_size[2] / 2) + 1
	// Дырка чуть за краем экрана тоже открывает крышу на экране.
	var/search_range = max(half_x, half_y) + Z_LOOK_RADIUS_SECOND

	var/list/eyes = list() // eyes[высота] = тайл в столбце камеры на этой высоте
	var/list/below_windows
	var/list/own_view
	var/list/window_views = list() // window_views[высота] = открытое через окна

	if(z_look_depth > 0)
		own_view = get_z_look_own_view(search_range)
		var/turf/level_turf = locate(z_look_eye.x, z_look_eye.y, z)
		for(var/height in 1 to z_look_depth)
			level_turf = level_turf && get_step_multiz(level_turf, UP)
			if(!level_turf)
				return
			eyes += level_turf
			window_views += list(get_z_look_window_view(level_turf, get_z_look_radius(height), search_range))
	else
		below_windows = get_z_look_window_view(z_look_eye, get_z_look_radius(-z_look_depth), search_range, -z_look_depth)

	z_look_client = client
	z_look_images = list()
	var/list/hidden = list()

	for(var/tx in max(1, z_look_eye.x - half_x) to min(world.maxx, z_look_eye.x + half_x))
		for(var/ty in max(1, z_look_eye.y - half_y) to min(world.maxy, z_look_eye.y + half_y))
			var/turf/target = locate(tx, ty, z_look_eye.z)
			if(!target)
				continue
			var/key = "[tx],[ty]"
			var/is_visible = FALSE
			if(z_look_depth > 0)
				var/turf/surface = target
				var/height = z_look_depth
				while(height > 0 && is_z_look_openspace(surface))
					var/turf/under = get_step_multiz(surface, DOWN)
					if(!under)
						break
					surface = under
					height--
				if(height > 0)
					var/turf/eye = eyes[height]
					var/list/through_window = window_views[height]
					is_visible = through_window[key] || is_z_look_roof_seen(eye, surface, get_z_look_radius(height))
				else
					is_visible = own_view[key]
					if(!is_visible)
						is_visible = TRUE
						for(var/level in 1 to z_look_depth)
							var/turf/eye = eyes[level]
							if(!has_z_look_line(eye, locate(tx, ty, eye.z), get_z_look_radius(level)))
								is_visible = FALSE
								break
			else
				var/depth = -z_look_depth
				is_visible = is_z_look_open_above(target, depth) || below_windows[key] || is_z_look_under_floor_seen(target, depth, get_z_look_radius(depth))
			if(!is_visible)
				hidden += target
				z_look_images += make_z_look_blocker(target)

	z_look_images += make_z_look_darkness(hidden)
	client.images += z_look_images

/mob/living/proc/update_z_look_blur()
	var/blur = get_z_look_blur()
	if(blur == z_look_blur)
		return
	z_look_blur = blur
	if(!hud_used)
		return
	for(var/key in hud_used.plane_masters)
		var/atom/movable/screen/plane_master/master = hud_used.plane_masters[key]
		master.backdrop(src)

/// Сбрасывает всё, что добавил многоуровневый обзор. Камеру не трогает.
/mob/living/proc/clear_z_look()
	z_look_depth = 0
	z_look_eye = null
	clear_z_look_mask()
	update_z_look_blur()

/atom/movable/screen/plane_master/proc/apply_z_look_blur(mob/mymob)
	if(!isliving(mymob))
		return
	var/mob/living/viewer = mymob
	if(viewer.z_look_blur > 0)
		filters += GAUSSIAN_BLUR(viewer.z_look_blur)

/atom/movable/screen/plane_master/floor/backdrop(mob/mymob)
	. = ..()
	apply_z_look_blur(mymob)

/atom/movable/screen/plane_master/game_world/backdrop(mob/mymob)
	. = ..()
	apply_z_look_blur(mymob)

/atom/movable/screen/plane_master/game_world_fov_hidden/backdrop(mob/mymob, skip_unchanged = FALSE)
	var/mob/living/viewer = mymob
	if(istype(viewer) && viewer.z_look_blur > 0)
		skip_unchanged = FALSE
	. = ..(mymob, skip_unchanged)
	apply_z_look_blur(mymob)

/atom/movable/screen/plane_master/game_world_above/backdrop(mob/mymob)
	. = ..()
	apply_z_look_blur(mymob)

/atom/movable/screen/plane_master/game_world_below/backdrop(mob/mymob)
	. = ..()
	apply_z_look_blur(mymob)

/atom/movable/screen/plane_master/game_world_walls/backdrop(mob/mymob)
	. = ..()
	apply_z_look_blur(mymob)

/atom/movable/screen/plane_master/game_world_highest/backdrop(mob/mymob)
	clear_filters()
	apply_z_look_blur(mymob)
