// Обзор через несколько Z-уровней: Shift+F / Shift+ПКМ, затем Shift+колесо.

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

/// Радиус видимости на текущей глубине, null - без ограничения.
/mob/living/proc/get_z_look_radius()
	var/levels = abs(z_look_depth)
	if(levels < 2)
		return null
	return max(Z_LOOK_RADIUS_MIN, Z_LOOK_RADIUS_SECOND - (levels - 2))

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

/mob/living/proc/get_z_look_visible(radius, half_x, half_y)
	// Дырка, сквозь которую смотрим: при взгляде вверх это пол уровня камеры,
	// при взгляде вниз - пол уровнем выше камеры.
	var/turf/start = z_look_depth > 0 ? z_look_eye : get_step_multiz(z_look_eye, UP)
	var/list/visible = list()
	if(!start || !istransparentturf(start))
		return visible

	// Дырка чуть за краем экрана тоже может открывать тайлы на экране.
	var/reach_x = half_x + radius
	var/reach_y = half_y + radius
	var/list/hole = list(start)
	var/list/checked = list()
	checked[start] = TRUE
	var/index = 0
	while(index < length(hole))
		var/turf/open_turf = hole[++index]
		var/turf/projected = locate(open_turf.x, open_turf.y, z_look_eye.z)
		for(var/turf/near as anything in RANGE_TURFS(radius, projected))
			visible[near] = TRUE
		for(var/turf/next as anything in RANGE_TURFS(1, open_turf))
			if(checked[next])
				continue
			checked[next] = TRUE
			if(abs(next.x - z_look_eye.x) > reach_x || abs(next.y - z_look_eye.y) > reach_y)
				continue
			if(istransparentturf(next))
				hole += next
	return visible

/// Закрывает чёрным всё, что дальше радиуса от края опенспейса.

/mob/living/proc/update_z_look_mask()
	clear_z_look_mask()
	var/radius = get_z_look_radius()
	if(isnull(radius) || !client || !z_look_eye)
		return
	var/list/view_size = getviewsize(client.view)
	var/half_x = round(view_size[1] / 2) + 1
	var/half_y = round(view_size[2] / 2) + 1
	var/list/visible = get_z_look_visible(radius, half_x, half_y)
	z_look_client = client
	z_look_images = list()
	for(var/tx in max(1, z_look_eye.x - half_x) to min(world.maxx, z_look_eye.x + half_x))
		for(var/ty in max(1, z_look_eye.y - half_y) to min(world.maxy, z_look_eye.y + half_y))
			var/turf/hidden = locate(tx, ty, z_look_eye.z)
			if(visible[hidden])
				continue
			var/image/shade = image('icons/turf/floors.dmi', hidden, "grey")
			shade.color = "#000000"
			shade.plane = ABOVE_LIGHTING_PLANE
			shade.appearance_flags = RESET_COLOR | RESET_ALPHA | RESET_TRANSFORM
			shade.mouse_opacity = MOUSE_OPACITY_OPAQUE // чтобы не кликали по скрытому
			z_look_images += shade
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

// Размытие дописывается после штатного backdrop(), который сначала очищает фильтры.
// add_filter() здесь не подходит: он стёр бы фильтры, добавленные напрямую.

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
		skip_unchanged = FALSE // иначе размытие добавится повторно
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
