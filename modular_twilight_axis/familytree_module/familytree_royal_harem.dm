/datum/controller/subsystem/familytree/proc/is_royal_harem_job(datum/job/job)
	return istype(job, /datum/job/roguetown/harem)

/datum/job/roguetown/harem/special_check_latejoin(client/C)
	return SSfamilytree.royal_partner_candidate_allowed(C, src)

/datum/job/roguetown/harem/after_spawn(mob/living/L, mob/M, latejoin = TRUE)
	. = ..()
	if(!ishuman(L))
		return
	var/mob/living/carbon/human/H = L
	SSfamilytree.prepare_sultan_harem_member(H)

/datum/controller/subsystem/familytree/proc/prepare_sultan_harem_member(mob/living/carbon/human/H)
	if(!H)
		return
	if(H.client?.prefs)
		H.client.prefs.polygamy_mode |= POLYGAMY_ALLOW_BE_SECOND
	H.polygamy_mode |= POLYGAMY_ALLOW_BE_SECOND
	give_sultan_surname(H, TRUE)

/// Хук после появления правителя: лорда и султана.
/mob/proc/royal_partner_choice()
	if(!ishuman(src))
		return
	var/mob/living/carbon/human/H = src
	if(QDELETED(H))
		return
	if(!H.client?.prefs)
		addtimer(CALLBACK(H, TYPE_PROC_REF(/mob, royal_partner_choice)), 5 SECONDS)
		return
	H.client.prefs.familytree_module_load_character()
	SSfamilytree.refresh_royal_partner_jobs(H, H.client.prefs)
