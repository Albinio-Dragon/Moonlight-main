// Родные окна input() и alert() не видны переводчику. Игроку с запущенным переводчиком тот же вопрос
// открывается в TGUI, у всех остальных остаётся прежнее родное окно.

/proc/ss13tr_client_of(who)
	if(istype(who, /client))
		return who
	if(ismob(who))
		var/mob/M = who
		return M.client
	return null

/// alert() с теми же аргументами
/proc/ss13tr_alert(a1, a2, a3, a4, a5, a6)
	var/who = usr
	var/message = a1
	var/title = a2
	var/list/buttons = list(a3, a4, a5)
	if(ismob(a1) || istype(a1, /client))
		who = a1
		message = a2
		title = a3
		buttons = list(a4, a5, a6)
	var/client/C = ss13tr_client_of(who)
	if(!C?.ss13tr_active())
		// Пустые кнопки alert() пропускает сам
		return alert(a1, a2, a3, a4, a5, a6)
	var/list/shown = list()
	for(var/button in buttons)
		if(button)
			shown += button
	if(!length(shown))
		shown += "Ok"
	// alert() нельзя закрыть без ответа, поэтому окно открывается снова, пока игрок на связи
	var/answer
	while(isnull(answer) && C)
		answer = tgui_alert(who, "[message]", title ? "[title]" : "", shown)
	return answer

/// input(): kind = "text", "message", "num" или "list"; required = в исходном вызове не было null
/proc/ss13tr_input(kind, required, choices, a1, a2, a3, a4)
	var/who = usr
	var/message = a1
	var/title = a2
	var/default = a3
	if(ismob(a1) || istype(a1, /client))
		who = a1
		message = a2
		title = a3
		default = a4
	var/client/C = ss13tr_client_of(who)
	if(!C?.ss13tr_active())
		switch(kind)
			if("message")
				if(required)
					return input(who, message, title, default) as message
				return input(who, message, title, default) as message|null
			if("num")
				if(required)
					return input(who, message, title, default) as num
				return input(who, message, title, default) as num|null
			if("list")
				if(required)
					return input(who, message, title, default) in choices
				return input(who, message, title, default) as null|anything in choices
		if(required)
			return input(who, message, title, default) as text
		return input(who, message, title, default) as text|null

	// Родному окну можно передать заголовком объект, TGUI нужен текст
	var/heading = title ? "[title]" : "Input"
	var/answer
	while(C)
		switch(kind)
			if("num")
				answer = tgui_input_number(who, "[message]", heading, isnum(default) ? default : (text2num("[default]") || 0), INFINITY, -INFINITY, round_value = FALSE)
			if("list")
				var/list/items = list()
				for(var/item in choices)
					items += list(item)
				if(!length(items))
					return null
				answer = tgui_input_list(who, "[message]", heading, items, default)
			else
				answer = tgui_input_text(who, "[message]", heading, isnull(default) ? null : "[default]", multiline = (kind == "message"), encode = FALSE)
		// Числа и список в обязательном вопросе родное окно не давало отменить, поэтому спрашиваем снова.
		// Пустой ответ на обязательный текст был возможен, поэтому отмена даёт пустую строку.
		if(!isnull(answer) || !required)
			break
		if(kind == "text" || kind == "message")
			return ""
	return answer
