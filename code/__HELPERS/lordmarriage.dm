/mob/proc/lord_marriage_choice()

	var/datum/job/consort_job = SSjob.GetJob("Consort")

	if (consort_job.total_positions > 0) //same safety i suppose
		return

	if(!client)
		addtimer(CALLBACK(src, PROC_REF(lord_marriage_choice)), 50)
		return
	var/marriage_choice = list("alone (Consort Disabled)","supported (Consort Enabled)")
	var/choice = ss13tr_input("list", TRUE, marriage_choice, src, "I stand...", "ROGUETOWN - Consort Options", null)
	switch(choice)
		if("supported (Consort Enabled)")
			consort_job.total_positions = 1
			consort_job.spawn_positions = 1
