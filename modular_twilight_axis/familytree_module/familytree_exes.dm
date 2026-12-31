// Бывшие супруги, заданные настройками персонажа: без брака и развода в раунде.
// Связь - ребро former_spouse между людьми, без привязки к дому: никто никого не переселяет.

/datum/controller/subsystem/familytree
	/// ckey тех, кому уже создан бывший супруг по имени из настроек
	var/list/familytree_npc_exes = list()

/datum/controller/subsystem/familytree/proc/familytree_get_exes(mob/living/carbon/human/H) as /list
	var/list/out = list()
	var/datum/family_node/node = get_family_node(H)
	if(!node)
		return out
	for(var/datum/family_edge/edge as anything in node.get_edges_of_type("former_spouse"))
		var/datum/family_node/other = edge.other_end(node)
		// Снова поженившиеся бывшими не считаются.
		if(other?.person && !(other.person in out) && !node.has_edge_to(other, "spouse", FALSE))
			out += other.person
	return out

/datum/controller/subsystem/familytree/proc/familytree_are_exes(mob/living/carbon/human/A, mob/living/carbon/human/B)
	return B in familytree_get_exes(A)

/datum/controller/subsystem/familytree/proc/familytree_add_ex(mob/living/carbon/human/A, mob/living/carbon/human/B)
	if(!A || !B || A == B)
		return FALSE
	for(var/mob/living/carbon/human/H in list(A, B))
		if(!get_family_node(H))
			get_or_create_family_node(H, H.family_datum)
			RegisterSignal(H, COMSIG_PARENT_QDELETING, PROC_REF(graph_on_person_qdeleting), override = TRUE)
	return !!add_family_edge(get_family_node(A), get_family_node(B), "former_spouse", null, 0, "player_prefs", FALSE)

/proc/familytree_ex_term(mob/living/carbon/human/H)
	switch(H?.gender)
		if(MALE)
			return "ex-husband"
		if(FEMALE)
			return "ex-wife"
	return "ex-spouse"

/datum/controller/subsystem/familytree/proc/familytree_create_npc_ex(mob/living/carbon/human/H, ex_name)
	var/mob/living/carbon/human/dummy/npc = new()
	var/same = H.familytree_pref && H.gender_choice_pref == SAME_GENDER
	npc.gender = same ? H.gender : (H.gender == MALE ? FEMALE : MALE)
	npc.age = H.age
	npc.real_name = ex_name
	if(H.dna?.species)
		set_species_type(npc, H.dna.species.type)
	return familytree_add_ex(H, npc)

/datum/controller/subsystem/familytree/proc/familytree_ex_allowed(mob/living/carbon/human/seeker, mob/living/carbon/human/candidate)
	if(seeker == candidate || seeker.ckey == candidate.ckey)
		return FALSE
	if(is_isolated(seeker) != is_isolated(candidate))
		return FALSE
	if(familytree_affair_refusals["ex|[familytree_affair_refusal_key(seeker, candidate)]"])
		return FALSE
	if((candidate in familytree_current_spouses(seeker)) || familytree_pair_blocked(seeker, candidate))
		return FALSE
	if(seeker.family_datum && seeker.family_datum == candidate.family_datum)
		return FALSE
	// Бывший брак подчиняется тем же сословным правилам, что и брак.
	if(!familytree_estates_compatible(seeker, candidate))
		return FALSE
	var/datum/familytree_prefs/seeker_prefs = familytree_get_round_prefs(seeker)
	var/datum/familytree_prefs/candidate_prefs = familytree_get_round_prefs(candidate)
	if(!seeker_prefs || !candidate_prefs)
		return FALSE
	return familytree_affair_preferences_match(seeker_prefs, seeker, candidate) && familytree_affair_preferences_match(candidate_prefs, candidate, seeker)

/datum/controller/subsystem/familytree/proc/familytree_ex_search()
	if(round_disabled)
		return
	var/list/seekers = list()
	var/list/willing = list()
	for(var/mob/living/carbon/human/H in GLOB.mob_list)
		if(!familytree_affair_eligible(H))
			continue
		var/datum/familytree_prefs/locked = familytree_get_round_prefs(H, TRUE)
		if(!locked)
			continue
		if(length(locked.ex_npc_name) && !familytree_npc_exes[H.ckey])
			familytree_npc_exes[H.ckey] = TRUE
			familytree_create_npc_ex(H, locked.ex_npc_name)
		// Игрока-бывшего подбираем одного на персонажа.
		var/has_player_ex = FALSE
		for(var/mob/living/carbon/human/ex in familytree_get_exes(H))
			if(!istype(ex, /mob/living/carbon/human/dummy))
				has_player_ex = TRUE
		if(has_player_ex)
			continue
		if(locked.ex_mode & EX_SEEK)
			seekers += H
		if(locked.ex_mode & EX_WILLING)
			willing += H

	familytree_ex_children()

	for(var/mob/living/carbon/human/seeker as anything in shuffle(seekers))
		if(familytree_affair_busy[seeker.ckey] || !(seeker in seekers))
			continue
		var/mob/living/carbon/human/chosen
		for(var/mob/living/carbon/human/candidate as anything in shuffle(willing))
			if(familytree_affair_busy[candidate.ckey] || !familytree_ex_allowed(seeker, candidate))
				continue
			if(!chosen)
				chosen = candidate
			if(familytree_targets_name(seeker, candidate))
				chosen = candidate
				break
		if(!chosen)
			continue
		willing -= chosen
		seekers -= chosen
		familytree_affair_busy[seeker.ckey] = TRUE
		familytree_affair_busy[chosen.ckey] = TRUE
		INVOKE_ASYNC(src, PROC_REF(familytree_ex_offer), seeker, chosen)

/datum/controller/subsystem/familytree/proc/familytree_ex_ask(mob/living/carbon/human/asked, mob/living/carbon/human/other)
	return tgui_alert(asked, "Кто-то может оказаться вашим бывшим супругом. Раса: [other.dna?.species?.name || "неизвестна"].\n\nВы были женаты и расстались. Имя вы узнаете, только если согласятся оба.", "Бывший брак", list("Да", "Нет"), 60 SECONDS) == "Да"

/datum/controller/subsystem/familytree/proc/familytree_ex_offer(mob/living/carbon/human/seeker, mob/living/carbon/human/candidate)
	var/seeker_ckey = seeker.ckey
	var/candidate_ckey = candidate.ckey
	var/refusal_key = "ex|[familytree_affair_refusal_key(seeker, candidate)]"

	var/refuser_ckey
	if(!familytree_ex_ask(seeker, candidate))
		refuser_ckey = seeker_ckey
	else if(!QDELETED(candidate) && !familytree_ex_ask(candidate, seeker))
		refuser_ckey = candidate_ckey

	familytree_affair_busy -= seeker_ckey
	familytree_affair_busy -= candidate_ckey

	if(refuser_ckey)
		familytree_affair_refusals[refusal_key] = TRUE
		familytree_affair_cooldowns[refuser_ckey] = world.time + 10 MINUTES
		return
	if(QDELETED(seeker) || QDELETED(candidate) || !familytree_add_ex(seeker, candidate))
		return
	to_chat(seeker, span_notice("[candidate.real_name] - ваш бывший брак. Смотрите \"My Family\"."))
	to_chat(candidate, span_notice("[seeker.real_name] - ваш бывший брак. Смотрите \"My Family\"."))
	ftlog("EX: [seeker.real_name] + [candidate.real_name]")

/mob/living/carbon/human/proc/familytree_shows_exes()
	return client?.prefs ? client.prefs.show_exes : TRUE

/// Записи "Бывшие супруги": работают и у тех, кто не состоит ни в одном доме.
/mob/living/carbon/human/proc/familytree_build_ex_entries()
	var/list/entries = list()
	if(!familytree_shows_exes())
		return entries
	for(var/mob/living/carbon/human/ex as anything in SSfamilytree.familytree_get_exes(src))
		var/list/entry = familytree_build_bond_display_entry(ex, familytree_ex_term(ex))
		if(entry)
			entries += list(entry)
	// Без своего дома общие дети иначе нигде не видны.
	var/datum/family_node/node = SSfamilytree.get_family_node(src)
	if(!family_member_datum && node)
		for(var/datum/family_node/child_node as anything in node.get_child_nodes())
			if(!child_node.person)
				continue
			var/list/entry = familytree_build_bond_display_entry(child_node.person, child_node.person.gender == FEMALE ? "daughter" : "son")
			if(entry)
				entries += list(entry)
	return entries

// Дети от бывшего брака. Проверяется тем же таймером, что и подбор бывших:
// бывший и ребёнок появляются в разное время и в любом порядке.

/datum/controller/subsystem/familytree
	/// ckey тех, кому уже создан ребёнок-NPC от бывшего брака
	var/list/familytree_npc_ex_children = list()

/datum/controller/subsystem/familytree/proc/familytree_ex_children()
	for(var/mob/living/carbon/human/H in GLOB.mob_list)
		if(!H.client || !H.ckey || H.familytree_opted_out || !H.family_member_datum?.family)
			continue
		var/datum/familytree_prefs/locked = familytree_get_round_prefs(H)
		if(!locked)
			continue
		var/mob/living/carbon/human/ex = familytree_pick_child_ex(H)
		if(!ex)
			continue
		if(length(locked.ex_child_name) && !familytree_npc_ex_children[H.ckey])
			familytree_create_npc_ex_child(H, ex, locked.ex_child_name)
		if(locked.ex_child_mode & EXCHILD_PARENT)
			familytree_link_ex_children(H, ex)

/// Игрок-бывший важнее NPC. Без своего согласия игрок чужих детей не получает.
/datum/controller/subsystem/familytree/proc/familytree_pick_child_ex(mob/living/carbon/human/H)
	var/mob/living/carbon/human/npc_ex
	for(var/mob/living/carbon/human/ex as anything in familytree_get_exes(H))
		if(istype(ex, /mob/living/carbon/human/dummy))
			npc_ex = ex
			continue
		var/datum/familytree_prefs/ex_prefs = familytree_get_round_prefs(ex)
		if(ex_prefs && (ex_prefs.ex_child_mode & EXCHILD_PARENT))
			return ex
	return npc_ex

/datum/controller/subsystem/familytree/proc/familytree_link_ex_children(mob/living/carbon/human/H, mob/living/carbon/human/ex)
	var/datum/family_member/parent = H.family_member_datum
	for(var/datum/family_member/child as anything in parent.get_child_members())
		var/mob/living/carbon/human/person = child?.person
		if(!person || child.cosmetic || child.phantom || person == ex)
			continue
		var/datum/familytree_prefs/child_prefs = familytree_get_round_prefs(person, TRUE)
		if(!child_prefs || !(child_prefs.ex_child_mode & EXCHILD_CHILD))
			continue
		// У внебрачного ребёнка родители по крови уже названы.
		var/affair_child = FALSE
		for(var/datum/family_affair/affair as anything in familytree_affairs)
			if(affair.find_child(person))
				affair_child = TRUE
		if(affair_child)
			continue
		if(!familytree_ex_child_fits(H, ex, person, child.family))
			continue
		if(!familytree_set_ex_parent(child, parent, ex))
			continue
		// Из-за нынешнего супруга ребёнок мог считаться приёмным, а он родной.
		if(child.adoption_status)
			child.adoption_status = FALSE
			graph_sync_adoption_status(person, FALSE)
		to_chat(person, span_notice("Вы - ребёнок от прошлого брака: [H.real_name] и [ex.real_name]."))
		to_chat(H, span_notice("[person.real_name] - ваш общий ребёнок с [ex.real_name] от прошлого брака."))
		if(ex.client)
			to_chat(ex, span_notice("[person.real_name] - ваш общий ребёнок с [H.real_name] от прошлого брака."))
		ftlog("EX CHILD: [person.real_name] of [H.real_name] + [ex.real_name]")

/// Возраст, раса и пол обоих позволяют им быть кровными родителями.
/datum/controller/subsystem/familytree/proc/familytree_ex_child_fits(mob/living/carbon/human/H, mob/living/carbon/human/ex, mob/living/carbon/human/child, datum/heritage/house)
	if(!CanBeParentOf(H, child))
		return FALSE
	// У NPC нет органов, поэтому для него сравниваются только пол и раса.
	if(istype(ex, /mob/living/carbon/human/dummy))
		return ex.gender != H.gender && familytree_biological_parent_allowed(H, child, house)
	return CanBeParentOf(ex, child) && familytree_biological_parent_pair_allowed(H, ex, child, house)

/// Записывает бывшего вторым родителем вместо нынешнего супруга.
/datum/controller/subsystem/familytree/proc/familytree_set_ex_parent(datum/family_member/child, datum/family_member/parent, mob/living/carbon/human/ex)
	var/datum/family_node/child_node = get_family_node(child.person) || get_or_create_family_node(child.person, null)
	var/datum/family_node/ex_node = get_family_node(ex)
	if(!child_node || !ex_node)
		return FALSE
	// Уже записан, или второй родитель - бывший без своего дома.
	for(var/datum/family_node/parent_node as anything in child_node.get_parent_nodes())
		if(parent_node.person == ex)
			return FALSE
		if(parent_node.person && parent_node.person != parent.person && !parent_node.person.family_member_datum)
			return FALSE

	var/list/replaced = list()
	for(var/datum/family_member/other as anything in child.get_parent_members())
		if(other == parent)
			continue
		if(other.person == ex)
			return FALSE
		// Заменяется только нынешний супруг родителя: другого родителя не трогаем.
		if(other.person && !other.phantom && !(other in parent.get_spouse_members()))
			return FALSE
		// Ребёнок сам назвал этого родителя по имени.
		if(familytree_targets_name(child.person, other.person))
			return FALSE
		replaced += other
	for(var/datum/family_member/other as anything in replaced)
		child.RemoveParent(other)

	if(istype(ex, /mob/living/carbon/human/dummy))
		var/datum/family_member/ex_member = ex.family_member_datum
		if(!ex_member)
			ex_member = child.family.CreateCosmeticFamilyMember(ex)
			ex_member.generation = parent.generation
		var/old_adoption_status = child.adoption_status
		// Пол, расу и возраст уже проверил вызывающий.
		child.adoption_status = TRUE
		. = child.AddParent(ex_member)
		child.adoption_status = old_adoption_status
		return

	// Бывший-игрок может не иметь дома, поэтому связь пишется прямо в граф.
	return !!add_family_edge(ex_node, child_node, child.adoption_status ? "adoptive_parent_child" : "parent_child", null, 0, "player_prefs", TRUE)

/datum/controller/subsystem/familytree/proc/familytree_create_npc_ex_child(mob/living/carbon/human/H, mob/living/carbon/human/ex, child_name)
	var/datum/family_member/parent = H.family_member_datum
	var/datum/heritage/house = parent.family
	var/mob/living/carbon/human/dummy/npc = new()
	npc.gender = prob(50) ? MALE : FEMALE
	npc.age = AGE_ADULT
	npc.real_name = child_name
	// Слишком молодому персонажу взрослый ребёнок не положен.
	if(!CanBeParentOf(H, npc))
		qdel(npc)
		return FALSE
	if(H.dna?.species)
		set_species_type(npc, H.dna.species.type)

	var/datum/family_member/child = house.CreateCosmeticFamilyMember(npc)
	if(!child)
		qdel(npc)
		return FALSE
	child.generation = parent.generation + 1
	if(!child.AddParent(parent))
		house.RemoveFamilyMember(child)
		qdel(npc)
		return FALSE
	familytree_set_ex_parent(child, parent, ex)
	familytree_npc_ex_children[H.ckey] = TRUE
	to_chat(H, span_notice("[child_name] - ваш ребёнок от прошлого брака с [ex.real_name]."))
	if(ex.client)
		to_chat(ex, span_notice("[child_name] - ваш ребёнок от прошлого брака с [H.real_name]."))
	ftlog("EX NPC CHILD: [child_name] of [H.real_name] + [ex.real_name]")
	return TRUE
