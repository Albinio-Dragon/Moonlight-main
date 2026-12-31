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

/// Настоящий мульти-Z опенспейс (дырка/небо), а не обычный пол/крыша.
/proc/is_z_look_openspace(turf/T)
	return istype(T, /turf/open/transparent/openspace)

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

/// Радиус от края опенспейса: 1 Z над игроком = 3, 2 Z = 2, 3 Z+ = 1.
/mob/living/proc/get_z_look_radius()
	var/levels = abs(z_look_depth)
	if(levels < 1)
		return null
	return max(Z_LOOK_RADIUS_MIN, Z_LOOK_RADIUS_SECOND - (levels - 1))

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

/// Плоскость, на которой рисуем затемнение.
/mob/living/proc/get_z_look_shade_plane()
	if(hud_used)
		for(var/key in hud_used.plane_masters)
			var/atom/movable/screen/plane_master/master = hud_used.plane_masters[key]
			if(istype(master, /atom/movable/screen/plane_master/game_world_highest))
				return master.plane
	return ABOVE_LIGHTING_PLANE

/// Обычная маска взгляда (dview) на уровне target_z из столбца камеры.
/mob/living/proc/get_z_look_level_mask(view_range, target_z)
	var/list/mask = list()
	var/turf/center = locate(z_look_eye.x, z_look_eye.y, target_z)
	if(!center)
		return mask
	FOR_DVIEW(var/turf/seen, view_range, center, 0)
		mask["[seen.x],[seen.y]"] = TRUE
	FOR_DVIEW_END
	return mask

/// Маска уровня игрока, урезанная всеми промежуточными уровнями до камеры.
/mob/living/proc/get_z_look_combined_mask(view_range)
	var/list/combined = get_z_look_level_mask(view_range, z)
	var/step_dir = z_look_depth > 0 ? UP : DOWN
	var/turf/cur = locate(z_look_eye.x, z_look_eye.y, z)
	for(var/i in 1 to abs(z_look_depth) - 1)
		cur = get_step_multiz(cur, step_dir)
		if(!cur)
			break
		var/list/level_mask = get_z_look_level_mask(view_range, cur.z)
		for(var/key in combined.Copy())
			if(!level_mask[key])
				combined -= key
	return combined

/// Круг обзора от края видимого опенспейса:
/// для всех опенспейс-тайлов на уровне дырки, которые видны снизу (combined_mask),
/// открываем RANGE_TURFS(radius, projected) на уровне камеры.
/mob/living/proc/get_z_look_visible_roof(radius, half_x, half_y, list/combined_mask)
	var/list/visible = list()
	if(!z_look_eye)
		return visible

	var/search_range = max(half_x, half_y) + radius
	var/turf/hole_center = z_look_depth > 0 ? z_look_eye : get_step_multiz(z_look_eye, UP)
	if(!hole_center)
		return visible

	var/turf/scan_center = locate(z_look_eye.x, z_look_eye.y, hole_center.z)
	if(!scan_center)
		return visible

	for(var/turf/check as anything in RANGE_TURFS(search_range, scan_center))
		if(!is_z_look_openspace(check))
			continue
		if(combined_mask && !combined_mask["[check.x],[check.y]"])
			continue

		var/turf/projected = locate(check.x, check.y, z_look_eye.z)
		if(!projected)
			continue

		for(var/turf/near as anything in RANGE_TURFS(radius, projected))
			visible[near] = TRUE

	return visible

/// Одна чёрная плитка маски. Заодно перехватывает клики по скрытому.
/mob/living/proc/make_z_look_shade(turf/target, shade_plane)
	var/image/shade = image('icons/turf/floors.dmi', target, "grey")
	shade.color = "#000000"
	shade.plane = shade_plane
	shade.appearance_flags = RESET_COLOR | RESET_ALPHA | RESET_TRANSFORM
	shade.mouse_opacity = MOUSE_OPACITY_OPAQUE
	return shade

/// Накладывает маску:
/// - опенспейс на уровне камеры виден, только если игрок видит его снизу (combined_mask);
/// - крыша/пол/стены видны в радиусе от края видимого опенспейса (visible_roof);
/// - скрытое закрывается чёрным, в том числе на соседнем уровне, и блокирует мышь.
/mob/living/proc/update_z_look_mask()
	clear_z_look_mask()

	var/radius = get_z_look_radius()
	if(isnull(radius) || !client || !z_look_eye)
		return

	var/list/view_size = getviewsize(client.view)
	var/half_x = round(view_size[1] / 2) + 1
	var/half_y = round(view_size[2] / 2) + 1
	var/search_range = max(half_x, half_y) + radius

	var/list/combined_mask = get_z_look_combined_mask(search_range)
	var/list/visible_roof = get_z_look_visible_roof(radius, half_x, half_y, combined_mask)

	var/cam_z = z_look_eye.z
	var/turf/adj_turf = get_step_multiz(z_look_eye, z_look_depth > 0 ? DOWN : UP)
	var/shade_plane = get_z_look_shade_plane()

	z_look_client = client
	z_look_images = list()

	for(var/tx in max(1, z_look_eye.x - half_x) to min(world.maxx, z_look_eye.x + half_x))
		for(var/ty in max(1, z_look_eye.y - half_y) to min(world.maxy, z_look_eye.y + half_y))
			var/turf/target = locate(tx, ty, cam_z)
			if(!target)
				continue
			var/is_visible = is_z_look_openspace(target) ? combined_mask["[tx],[ty]"] : visible_roof[target]
			if(is_visible)
				continue
			z_look_images += make_z_look_shade(target, shade_plane)
			if(adj_turf)
				var/turf/adj_target = locate(tx, ty, adj_turf.z)
				if(adj_target)
					z_look_images += make_z_look_shade(adj_target, shade_plane)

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
