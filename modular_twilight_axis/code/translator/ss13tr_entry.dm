// Точки входа для программы перевода.
//
// Пузыри: сервер отдаёт странице statbrowser текст пузыря (функция ss13tr_translate), ждёт ответ
// и рисует пузырь уже по-английски, только этому игроку.
// OOC, adminhelp, молитва: отдельные глаголы с TGUI-окном вместо родного.
//
// Защита: ответ принимается только на номер, выданный сервером этому же клиенту, один раз и в течение
// пары секунд; он экранируется, обрезается и попадает лишь в картинку пузыря у отправившего.
// Он не становится речью или командой и не виден другим.

#define SS13TR_WAIT (2 SECONDS)
#define SS13TR_MAX_PENDING 10
#define SS13TR_MAX_TEXT 400

/client
	/// Программа умеет отвечать на запросы перевода
	var/ss13tr_hooks = FALSE
	/// Выданные номера -> ответ (null, пока его нет)
	var/list/ss13tr_pending
	var/ss13tr_serial = 0
	var/ss13tr_second = 0
	var/ss13tr_calls = 0
	/// REF цели -> номер последнего пузыря, чтобы опоздавший не затёр новый
	var/list/ss13tr_latest

/client/proc/ss13tr_receive(id, text)
	// Чужие, повторные и просроченные номера отбрасываются
	if(!(id in ss13tr_pending) || !isnull(ss13tr_pending[id]))
		return
	text = replacetext(replacetext("[text]", "\n", " "), ascii2text(13), "")
	ss13tr_pending[id] = copytext_char(text, 1, SS13TR_MAX_TEXT + 1)

/// Вызывает функцию на странице statbrowser и ждёт ответ программы. Спит. Возвращает текст без экранирования или null.
/client/proc/ss13tr_request(function, text)
	if(length(ss13tr_pending) >= SS13TR_MAX_PENDING)
		return null
	var/id = "[++ss13tr_serial]-[rand(100000, 999999)]"
	LAZYSET(ss13tr_pending, id, null)
	src << output(list2params(list(id, copytext_char("[text]", 1, SS13TR_MAX_TEXT + 1))), "statbrowser:[function]")
	var/deadline = world.time + SS13TR_WAIT
	while(src && isnull(ss13tr_pending?[id]) && world.time < deadline)
		sleep(1)
	if(!src)
		return null
	var/answer = ss13tr_pending?[id]
	LAZYREMOVE(ss13tr_pending, id)
	return answer

/// Перевод для показа этому игроку, уже экранированный
/client/proc/ss13tr_translate(text)
	var/answer = ss13tr_request("ss13tr_translate", text)
	return answer ? html_encode(answer) : null

// generate_image вызывается через INVOKE_ASYNC, поэтому здесь можно ждать, не задерживая чат.
// Текст сюда приходит уже после языковой шифровки: программа видит ровно то, что видел бы игрок.
/datum/chatmessage/generate_image(text, atom/target, mob/owner, list/extra_classes, lifespan)
	var/client/listener = owner?.client
	if(listener?.ss13tr_hooks && listener.ss13tr_active() && target)
		var/static/regex/tags = regex("<\[^>]*>", "g")
		var/static/regex/cyrillic = regex("\[а-яА-ЯёЁ]")
		var/plain = html_decode(tags.Replace("[text]", ""))
		if(cyrillic.Find(plain))
			var/where = REF(target)
			var/mine = listener.ss13tr_serial + 1
			LAZYSET(listener.ss13tr_latest, where, mine)
			var/translated = listener.ss13tr_translate(plain)
			if(QDELETED(src))
				return
			if(!listener || listener.ss13tr_latest?[where] != mine)
				qdel(src)
				return
			LAZYREMOVE(listener.ss13tr_latest, where)
			if(translated)
				text = translated
	return ..(text, target, owner, extra_classes, lifespan)

// ---------------------------------------------------------------- глаголы с переводимым окном
// Появляются только у игроков с программой. Вызывают обычные глаголы, так что все проверки прежние.

/client/proc/ss13tr_ooc()
	set name = "OOC (translate)"
	set category = "OOC"
	var/message = mob?.ss13tr_ask("OOC")
	if(length(message))
		ooc(message)

/client/proc/ss13tr_ahelp()
	set name = "Adminhelp (translate)"
	set category = "OOC"
	var/message = mob?.ss13tr_ask("Adminhelp", TRUE)
	if(length(message))
		adminhelp(message)

/client/proc/ss13tr_pray()
	set name = "Pray (translate)"
	set category = "OOC"
	var/message = mob?.ss13tr_ask("Pray", TRUE)
	if(length(message))
		mob.pray(message)

#undef SS13TR_WAIT
#undef SS13TR_MAX_PENDING
#undef SS13TR_MAX_TEXT
