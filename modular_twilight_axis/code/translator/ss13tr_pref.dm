// Настройка "перевод речи": объясняет, что нужна программа, и проверяет связь с ней туда и обратно.
// Путь к программе не спрашивается: сервер ничего не может запустить или прочитать на компьютере игрока.

/// Ссылка, где игрок берёт программу. Впишите адрес своего форка.
#define SS13TR_DOWNLOAD_URL ""

/datum/preferences
	/// Игрок хочет переводить речь
	var/ss13tr_wanted = FALSE

/datum/preferences/load_preferences()
	. = ..()
	if(!.)
		return
	var/savefile/S = new /savefile(path)
	S.cd = "/"
	S["ss13tr_wanted"] >> ss13tr_wanted
	ss13tr_wanted = !!ss13tr_wanted

/datum/preferences/save_preferences()
	. = ..()
	if(!.)
		return
	var/savefile/S = new /savefile(path)
	S.cd = "/"
	WRITE_FILE(S["ss13tr_wanted"], ss13tr_wanted)

/client/New(TopicData)
	. = ..()
	// Сервер первым спрашивает программу. Если её нет, на запрос просто никто не ответит
	addtimer(CALLBACK(src, PROC_REF(ss13tr_poll)), 5 SECONDS)
	// Даём программе и странице время подключиться
	addtimer(CALLBACK(src, PROC_REF(ss13tr_remind)), 1 MINUTES)

/// Спрашиваем, есть ли программа и включена ли она: первую минуту чаще, потом раз в 30 секунд.
/// Номер "0" не выдаётся, поэтому ответ "pong" здесь отбрасывается, важно только объявление о себе.
/client/proc/ss13tr_poll()
	src << output(list2params(list("0", "ping")), "statbrowser:ss13tr_ping")
	addtimer(CALLBACK(src, PROC_REF(ss13tr_poll)), ++ss13tr_polls < 6 ? 10 SECONDS : 30 SECONDS)

/client/proc/ss13tr_remind()
	if(prefs?.ss13tr_wanted && !ss13tr_active())
		to_chat(src, span_warning("Speech translation is on, but the translator program is not connected. Use OOC -> Speech Translation."))

/client/verb/ss13tr_speech()
	set name = "Speech Translation"
	set category = "OOC"

	if(!prefs)
		return
	if(prefs.ss13tr_wanted)
		switch(tgui_alert(src, "Speech translation is on.", "Speech Translation", list("Check connection", "Turn off", "Cancel")))
			if("Check connection")
				ss13tr_check()
			if("Turn off")
				prefs.ss13tr_wanted = FALSE
				prefs.save_preferences()
				to_chat(src, span_notice("Speech translation reminder is off. To stop translating, close the translator program."))
		return

	var/choice = tgui_alert(src, "Speech translation needs the SS13 Russian Translator program on your computer. You start the game with it.", "Speech Translation", list("I have it", "Get it", "Cancel"))
	switch(choice)
		if("I have it")
			prefs.ss13tr_wanted = TRUE
			prefs.save_preferences()
			ss13tr_check()
		if("Get it")
			var/url = SS13TR_DOWNLOAD_URL
			if(length(url))
				src << link(url)
			else
				to_chat(src, span_notice("Ask the admins for the download link."))

/// Пробный запрос: сервер -> страница -> программа -> сервер
/client/proc/ss13tr_check()
	to_chat(src, span_notice("Checking the translator..."))
	var/answer = ss13tr_request("ss13tr_ping", "ping")
	if(answer == "pong")
		to_chat(src, span_notice("Translator connected."))
	else if(answer == "off")
		to_chat(src, span_warning("The translator is running but paused. Press Ctrl+Alt+T to turn it on, then check again."))
	else if(ss13tr_active())
		to_chat(src, span_warning("The translator is running, but did not answer the test. Update it to the latest version from this server."))
	else
		to_chat(src, span_warning("Translator not found. Close BYOND, run 'SS13 Russian Translator.cmd', join again and repeat the check."))

#undef SS13TR_DOWNLOAD_URL
