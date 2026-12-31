// Тайные связи: любовники и их дети.
// Реестр намеренно не пишется в граф родства и семейное древо: так посторонний
// не может узнать о связи ни через панель семьи, ни через осмотр.
// Знают только пара и признанные дети, пока кто-то из пары не раскроет тайну сам.

/datum/family_affair_child
	var/datum/weakref/person_ref
	var/name
	var/revealed = FALSE

/datum/family_affair
	var/datum/weakref/first_ref
	var/datum/weakref/second_ref
	var/first_name
	var/second_name
	var/revealed = FALSE
	var/list/children = list()
	/// ckey тех, кто отказался от этой тайны рождения
	var/list/declined = list()

/datum/family_affair/New(mob/living/carbon/human/first, mob/living/carbon/human/second)
	. = ..()
	first_ref = WEAKREF(first)
	second_ref = WEAKREF(second)
	first_name = first?.real_name
	second_name = second?.real_name

/datum/family_affair/proc/first_partner()
	var/mob/living/carbon/human/H = first_ref?.resolve()
	return H

/datum/family_affair/proc/second_partner()
	var/mob/living/carbon/human/H = second_ref?.resolve()
	return H

/datum/family_affair/proc/is_partner(mob/living/carbon/human/H)
	return H && (H == first_partner() || H == second_partner())

/datum/family_affair/proc/find_child(mob/living/carbon/human/H)
	if(!H)
		return null
	for(var/datum/family_affair_child/child as anything in children)
		if(child.person_ref?.resolve() == H)
			return child
	return null

/datum/controller/subsystem/familytree
	var/list/familytree_affairs = list()
	/// ckey тех, кому прямо сейчас показано предложение
	var/list/familytree_affair_busy = list()
	/// пары ckey, где кто-то уже отказался
	var/list/familytree_affair_refusals = list()
	/// ckey -> world.time, раньше которого не предлагать снова
	var/list/familytree_affair_cooldowns = list()

/datum/controller/subsystem/familytree/proc/familytree_has_affair(mob/living/carbon/human/H)
	for(var/datum/family_affair/affair as anything in familytree_affairs)
		if(affair.is_partner(H))
			return TRUE
	return FALSE

/// Пара уже связана тайной: обычный подбор не должен делать их роднёй или супругами.
/datum/controller/subsystem/familytree/proc/familytree_affair_linked(mob/living/carbon/human/A, mob/living/carbon/human/B)
	for(var/datum/family_affair/affair as anything in familytree_affairs)
		if((affair.is_partner(A) || affair.find_child(A)) && (affair.is_partner(B) || affair.find_child(B)))
			return TRUE
	return FALSE

/datum/controller/subsystem/familytree/proc/familytree_affair_refusal_key(mob/living/carbon/human/A, mob/living/carbon/human/B)
	return A.ckey < B.ckey ? "[A.ckey]|[B.ckey]" : "[B.ckey]|[A.ckey]"

/datum/controller/subsystem/familytree/proc/familytree_affair_eligible(mob/living/carbon/human/H)
	if(!H || QDELETED(H) || istype(H, /mob/living/carbon/human/dummy))
		return FALSE
	if(!H.client || !H.ckey || !H.mind || H.stat == DEAD)
		return FALSE
	if(familytree_affair_busy[H.ckey] || familytree_affair_cooldowns[H.ckey] > world.time)
		return FALSE
	// Не выбравшего подкласс гнолла нельзя сводить по прежней расе.
	return !H.familytree_opted_out && is_familytree_player_busy(H) != "species pending"

/datum/controller/subsystem/familytree/proc/familytree_affair_preferences_match(datum/familytree_prefs/seeker_prefs, mob/living/carbon/human/seeker, mob/living/carbon/human/other)
	if(!pronoun_preference_matches(seeker_prefs.gender_choice_pref || ANY_GENDER, seeker.pronouns == other.pronouns))
		return FALSE
	var/species_type = other.dna?.species?.type
	switch(seeker_prefs.species_preference_mode)
		if("SAME_TYPE")
			if(species_type != seeker.dna?.species?.type)
				return FALSE
		if("SPECIFIC_TYPE")
			var/list/wanted = get_familytree_species_type_list(seeker_prefs.preferred_species_types)
			if(wanted.len && !(species_type in wanted))
				return FALSE
	switch(seeker_prefs.preferred_species_anatomy)
		if(1)
			return !!other.getorganslot(ORGAN_SLOT_PENIS)
		if(2)
			return !!other.getorganslot(ORGAN_SLOT_VAGINA)
	return TRUE

/datum/controller/subsystem/familytree/proc/familytree_affair_pair_allowed(mob/living/carbon/human/seeker, mob/living/carbon/human/candidate)
	if(seeker == candidate || seeker.ckey == candidate.ckey)
		return FALSE
	// Гноллы и гоблины-антагонисты сходятся только внутри своей группы.
	if(is_isolated(seeker) != is_isolated(candidate))
		return FALSE
	if(familytree_affair_refusals[familytree_affair_refusal_key(seeker, candidate)])
		return FALSE
	if(candidate in familytree_current_spouses(seeker))
		return FALSE
	// Родню по дому и древу в любовники не сводим.
	if(seeker.family_datum && seeker.family_datum == candidate.family_datum)
		return FALSE
	if(seeker.family_member_datum && candidate.family_member_datum)
		// Для чужих людей GetRelationshipTo отвечает "distant relative".
		var/relation = seeker.family_member_datum.GetRelationshipTo(candidate.family_member_datum)
		if(relation && relation != "distant relative")
			return FALSE
	if(familytree_pair_blocked(seeker, candidate))
		return FALSE
	var/datum/familytree_prefs/seeker_prefs = familytree_get_round_prefs(seeker)
	var/datum/familytree_prefs/candidate_prefs = familytree_get_round_prefs(candidate)
	if(!seeker_prefs || !candidate_prefs)
		return FALSE
	return familytree_affair_preferences_match(seeker_prefs, seeker, candidate) && familytree_affair_preferences_match(candidate_prefs, candidate, seeker)

/datum/controller/subsystem/familytree/proc/familytree_affair_search()
	if(round_disabled)
		return
	var/list/seekers = list()
	var/list/willing = list()
	for(var/mob/living/carbon/human/H in GLOB.mob_list)
		if(!familytree_affair_eligible(H) || familytree_has_affair(H))
			continue
		var/datum/familytree_prefs/locked = familytree_get_round_prefs(H, TRUE)
		if(!locked?.affair_mode)
			continue
		if((locked.affair_mode & AFFAIR_SEEK) && length(familytree_current_spouses(H)))
			seekers += H
		if(locked.affair_mode & AFFAIR_WILLING)
			willing += H

	for(var/mob/living/carbon/human/seeker as anything in shuffle(seekers))
		if(familytree_affair_busy[seeker.ckey])
			continue
		var/mob/living/carbon/human/chosen
		for(var/mob/living/carbon/human/candidate as anything in shuffle(willing))
			if(familytree_affair_busy[candidate.ckey] || !familytree_affair_pair_allowed(seeker, candidate))
				continue
			if(!chosen)
				chosen = candidate
			if(familytree_targets_name(seeker, candidate))
				chosen = candidate
				break
		if(!chosen)
			continue
		willing -= chosen
		familytree_affair_busy[seeker.ckey] = TRUE
		familytree_affair_busy[chosen.ckey] = TRUE
		INVOKE_ASYNC(src, PROC_REF(familytree_affair_offer), seeker, chosen)

/// Имя второй стороны не называется, пока не согласятся оба: иначе отказ выдавал бы тайну.
/datum/controller/subsystem/familytree/proc/familytree_affair_ask(mob/living/carbon/human/asked, mob/living/carbon/human/other)
	var/answer = tgui_alert(asked, "Кто-то может стать вам ближе, чем позволяет брак. Раса: [other.dna?.species?.name || "неизвестна"].\n\nИмя вы узнаете, только если согласятся оба.", "Тайная связь", list("Да", "Нет"), 60 SECONDS)
	return answer == "Да"

/datum/controller/subsystem/familytree/proc/familytree_affair_offer(mob/living/carbon/human/seeker, mob/living/carbon/human/candidate)
	var/seeker_ckey = seeker.ckey
	var/candidate_ckey = candidate.ckey
	var/refusal_key = familytree_affair_refusal_key(seeker, candidate)

	var/mob/living/carbon/human/refuser
	if(!familytree_affair_ask(seeker, candidate))
		refuser = seeker
	else if(!QDELETED(candidate) && !familytree_affair_ask(candidate, seeker))
		refuser = candidate

	familytree_affair_busy -= seeker_ckey
	familytree_affair_busy -= candidate_ckey

	if(refuser)
		familytree_affair_refusals[refusal_key] = TRUE
		familytree_affair_cooldowns[refuser == seeker ? seeker_ckey : candidate_ckey] = world.time + 10 MINUTES
		return
	if(QDELETED(seeker) || QDELETED(candidate) || familytree_has_affair(seeker) || familytree_has_affair(candidate))
		return
	familytree_create_affair(seeker, candidate)

/datum/controller/subsystem/familytree/proc/familytree_create_affair(mob/living/carbon/human/first, mob/living/carbon/human/second)
	if(!first || !second || first == second)
		return null
	var/datum/family_affair/affair = new(first, second)
	familytree_affairs += affair
	var/datum/familytree_prefs/first_prefs = familytree_get_round_prefs(first)
	var/datum/familytree_prefs/second_prefs = familytree_get_round_prefs(second)
	// Достаточно, чтобы скрывать хотел хотя бы один из двоих.
	var/hidden = (first_prefs ? first_prefs.affair_hidden : TRUE) || (second_prefs ? second_prefs.affair_hidden : TRUE)

	first.verbs |= /mob/living/carbon/human/proc/familytree_secret_ties
	second.verbs |= /mob/living/carbon/human/proc/familytree_secret_ties
	to_chat(first, span_love("Теперь вас с [second.real_name] связывает то, о чём не говорят вслух."))
	to_chat(second, span_love("Теперь вас с [first.real_name] связывает то, о чём не говорят вслух."))
	ftlog("AFFAIR: [first.real_name] + [second.real_name] hidden=[hidden]")
	if(!hidden)
		familytree_reveal_affair(affair)
	return affair

/datum/controller/subsystem/familytree/proc/familytree_affair_is_kin(mob/living/carbon/human/H, datum/family_affair/affair)
	for(var/mob/living/carbon/human/partner in list(affair.first_partner(), affair.second_partner()))
		if(H.family_datum && H.family_datum == partner.family_datum)
			return TRUE
		if(H in familytree_current_spouses(partner))
			return TRUE
	return FALSE

/datum/controller/subsystem/familytree/proc/familytree_affair_announce(datum/family_affair/affair, message)
	for(var/mob/living/carbon/human/H in GLOB.mob_list)
		if(!H.client)
			continue
		if(affair.is_partner(H) || affair.find_child(H) || familytree_affair_is_kin(H, affair))
			to_chat(H, span_notice(message))

/datum/controller/subsystem/familytree/proc/familytree_reveal_affair(datum/family_affair/affair)
	if(!affair || affair.revealed)
		return FALSE
	affair.revealed = TRUE
	familytree_affair_announce(affair, "Тайна раскрыта: [affair.first_name] и [affair.second_name] - любовники.")
	ftlog("AFFAIR REVEALED: [affair.first_name] + [affair.second_name]")
	return TRUE

/datum/controller/subsystem/familytree/proc/familytree_reveal_affair_child(datum/family_affair/affair, datum/family_affair_child/child)
	if(!affair || !child || child.revealed)
		return FALSE
	// Ребёнка нельзя признать прилюдно, не выдав связь.
	familytree_reveal_affair(affair)
	child.revealed = TRUE
	familytree_affair_announce(affair, "Тайна раскрыта: [child.name] - внебрачный ребёнок [affair.first_name] и [affair.second_name].")
	ftlog("AFFAIR CHILD REVEALED: [child.name]")
	return TRUE

/datum/controller/subsystem/familytree/proc/familytree_affair_can_be_child(datum/family_affair/affair, mob/living/carbon/human/child)
	var/mob/living/carbon/human/first = affair?.first_partner()
	var/mob/living/carbon/human/second = affair?.second_partner()
	if(!first || !second || !child || QDELETED(child) || child.stat == DEAD || !child.client)
		return FALSE
	if(affair.declined[child.ckey] || affair.is_partner(child) || familytree_has_affair_with_parent(child, first, second))
		return FALSE
	// Родители по крови у человека могут быть только одни.
	for(var/datum/family_affair/other as anything in familytree_affairs)
		if(other.find_child(child))
			return FALSE
	if((child in familytree_current_spouses(first)) || (child in familytree_current_spouses(second)))
		return FALSE
	if(!CanBeParentOf(first, child) || !CanBeParentOf(second, child))
		return FALSE
	return familytree_biological_parent_pair_allowed(first, second, child)

/// Ребёнок не может быть сам в связи с одним из будущих родителей.
/datum/controller/subsystem/familytree/proc/familytree_has_affair_with_parent(mob/living/carbon/human/child, mob/living/carbon/human/first, mob/living/carbon/human/second)
	for(var/datum/family_affair/affair as anything in familytree_affairs)
		if(affair.is_partner(child) && (affair.is_partner(first) || affair.is_partner(second)))
			return TRUE
	return FALSE

/datum/controller/subsystem/familytree/proc/familytree_add_affair_child(datum/family_affair/affair, mob/living/carbon/human/child)
	if(!familytree_affair_can_be_child(affair, child))
		return FALSE
	var/datum/family_affair_child/entry = new
	entry.person_ref = WEAKREF(child)
	entry.name = child.real_name
	affair.children += entry
	child.verbs |= /mob/living/carbon/human/proc/familytree_secret_ties
	for(var/mob/living/carbon/human/partner in list(affair.first_partner(), affair.second_partner()))
		to_chat(partner, span_notice("[child.real_name] знает теперь, что вы - родная кровь."))
	to_chat(child, span_notice("Ваши настоящие родители - [affair.first_name] и [affair.second_name]. Это тайна."))
	ftlog("AFFAIR CHILD: [child.real_name] of [affair.first_name] + [affair.second_name]")
	return TRUE

/// Что examiner знает о связи target с собой или со своим домом; null - ничего.
/datum/controller/subsystem/familytree/proc/familytree_affair_relation_text(mob/living/carbon/human/examiner, mob/living/carbon/human/target)
	if(!examiner || !target || examiner == target)
		return null
	var/female = target.gender == FEMALE
	for(var/datum/family_affair/affair as anything in familytree_affairs)
		var/target_partner = affair.is_partner(target)
		var/datum/family_affair_child/target_child = affair.find_child(target)
		if(!target_partner && !target_child)
			continue
		var/examiner_partner = affair.is_partner(examiner)
		if(examiner_partner || affair.find_child(examiner))
			if(target_partner)
				if(examiner_partner)
					return female ? "Ваша тайная любовница." : "Ваш тайный любовник."
				return female ? "Ваша родная мать." : "Ваш родной отец."
			if(examiner_partner)
				return female ? "Ваша внебрачная дочь." : "Ваш внебрачный сын."
			return female ? "Ваша сестра по крови." : "Ваш брат по крови."
		if(!familytree_affair_is_kin(examiner, affair))
			continue
		if(target_partner && affair.revealed)
			var/other_name = target == affair.first_partner() ? affair.second_name : affair.first_name
			return "[female ? "Любовница" : "Любовник"] [other_name]."
		if(target_child?.revealed)
			return "[female ? "Внебрачная дочь" : "Внебрачный сын"] [affair.first_name] и [affair.second_name]."
	return null

/// Записи для панели семьи: свои тайны и то, что раскрыто в доме.
/mob/living/carbon/human/proc/familytree_build_affair_entries()
	var/list/entries = list()
	var/list/seen = list()
	for(var/datum/family_affair/affair as anything in SSfamilytree.familytree_affairs)
		var/list/people = list(affair.first_partner(), affair.second_partner())
		for(var/datum/family_affair_child/child as anything in affair.children)
			people += child.person_ref?.resolve()
		for(var/mob/living/carbon/human/person in people)
			if(person == src || seen[person])
				continue
			var/text = SSfamilytree.familytree_affair_relation_text(src, person)
			if(!text)
				continue
			var/list/entry = familytree_build_bond_display_entry(person, replacetext(text, ".", ""))
			if(entry)
				entries += list(entry)
				seen[person] = TRUE
	return entries

/mob/living/carbon/human/proc/familytree_secret_ties()
	set name = "Тайные связи"
	set category = "IC.Family"

	var/datum/family_affair/affair
	for(var/datum/family_affair/candidate as anything in SSfamilytree.familytree_affairs)
		if(candidate.is_partner(src))
			affair = candidate
			break

	var/list/options = list("Посмотреть")
	if(affair)
		options += "Признать внебрачного ребёнка"
		if(!affair.revealed)
			options += "Раскрыть связь"
		for(var/datum/family_affair_child/child as anything in affair.children)
			if(!child.revealed)
				options += "Раскрыть ребёнка"
				break

	var/choice = tgui_input_list(src, "Что вы хотите сделать?", "Тайные связи", options)
	if(!choice || QDELETED(src) || stat != CONSCIOUS)
		return
	switch(choice)
		if("Посмотреть")
			familytree_open_family_panel("Тайные связи")
		if("Признать внебрачного ребёнка")
			familytree_offer_affair_child(affair)
		if("Раскрыть связь")
			if(tgui_alert(src, "Об этом узнают оба дома. Отменить будет нельзя.", "Раскрыть связь", list("Раскрыть", "Отмена")) == "Раскрыть")
				SSfamilytree.familytree_reveal_affair(affair)
		if("Раскрыть ребёнка")
			var/list/names = list()
			for(var/datum/family_affair_child/child as anything in affair.children)
				if(!child.revealed)
					names[child.name] = child
			var/picked = tgui_input_list(src, "Кого признать прилюдно? Отменить будет нельзя.", "Раскрыть ребёнка", names)
			if(picked)
				SSfamilytree.familytree_reveal_affair_child(affair, names[picked])

/mob/living/carbon/human/proc/familytree_offer_affair_child(datum/family_affair/affair)
	var/mob/living/carbon/human/other = affair.first_partner() == src ? affair.second_partner() : affair.first_partner()
	if(!other?.client)
		to_chat(src, span_warning("Второго родителя сейчас нет."))
		return
	var/list/nearby = list()
	for(var/mob/living/carbon/human/H in view(3, src))
		// Скрытое лицо не должно выдавать имя через этот список.
		if(H.get_face_name("U") != H.get_unmasked_name())
			continue
		if(SSfamilytree.familytree_affair_can_be_child(affair, H))
			nearby[H.real_name] = H
	if(!nearby.len)
		to_chat(src, span_warning("Рядом нет никого, кто мог бы быть вашим общим ребёнком: важны возраст и раса."))
		return
	var/picked = tgui_input_list(src, "Кто ваш общий ребёнок?", "Внебрачный ребёнок", nearby)
	var/mob/living/carbon/human/child = picked ? nearby[picked] : null
	if(!child)
		return
	if(tgui_alert(other, "[real_name] считает, что [child.real_name] - ваш общий ребёнок. Согласны открыть это самому ребёнку?", "Внебрачный ребёнок", list("Да", "Нет"), 60 SECONDS) != "Да")
		if(!QDELETED(src))
			to_chat(src, span_notice("Второй родитель не согласился."))
		return
	if(QDELETED(child))
		return
	var/child_ckey = child.ckey
	// Имена называются только после согласия: отказавшийся не должен узнать о связи.
	if(tgui_alert(child, "Кто-то хочет открыть вам тайну вашего рождения. Если согласитесь, вы узнаете настоящих родителей, и для вашего персонажа это станет правдой.", "Тайна рождения", list("Да", "Нет"), 60 SECONDS) != "Да")
		affair.declined[child_ckey] = TRUE
		if(!QDELETED(src))
			to_chat(src, span_notice("Эту тайну не захотели услышать."))
		return
	SSfamilytree.familytree_add_affair_child(affair, child)
