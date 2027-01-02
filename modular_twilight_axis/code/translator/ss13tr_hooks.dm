// Хуки под внешний переводчик (форк Wafflesome/ss13-russian-translator).
// Переводчик сам сообщает о себе раз в 30 секунд, игроку ничего включать не нужно.
// Глагол OOC -> Translator Mode остаётся для тех, у кого переводчик без этих правок.
//
// 1. Чат: такой игрок получает реплику без расового акцента.
// 2. Ввод: вместо родного окна input() открывается TGUI-окно, где Enter переводит и отправляет.

/// Этот текст ищет переводчик (SERVER_SAY_MARK в inject.js), менять только вместе с ним
#define SS13TR_SAY_MARK "Translator: Enter translates and sends"

/client
	/// Включено глаголом
	var/ss13tr_manual = FALSE
	/// До какого world.time переводчик считается запущенным
	var/ss13tr_until = 0

/client/proc/ss13tr_active()
	return ss13tr_manual || world.time < ss13tr_until

/client/Topic(href, href_list, hsrc)
	if(!href_list["ss13tr"])
		return ..(href, href_list, hsrc)
	if(!usr || usr != mob)
		return
	ss13tr_until = href_list["ss13tr"] == "1" ? world.time + 90 SECONDS : 0

/client/verb/ss13tr_toggle()
	set name = "Translator Mode"
	set category = "OOC"

	ss13tr_manual = !ss13tr_manual
	to_chat(src, span_notice("Translator mode: [ss13tr_manual ? "ON" : "AUTO"]."))

// ---------------------------------------------------------------- текст до акцента

/mob/living
	/// Реплика до расового акцента
	var/ss13tr_clean
	/// Та же реплика после акцента, по ней узнаём, что дальше текст не меняли
	var/ss13tr_accented

/datum/species/handle_speech(datum/source, list/speech_args)
	var/before = speech_args[SPEECH_MESSAGE]
	..(source, speech_args)
	var/mob/living/speaker = source
	if(!istype(speaker))
		return
	speaker.ss13tr_clean = trim(autopunct_bare(before))
	speaker.ss13tr_accented = speech_args[SPEECH_MESSAGE]

// Подменяем только при полном совпадении. Если после акцента текст исказили ещё чем-то
// (кляп, шёпот со звёздочками, крик капсом), слушатель получает то же, что и все.
// Незнакомый язык по-прежнему шифруется: это делает compose_message уже после подмены.
/mob/proc/ss13tr_pick(atom/movable/speaker, raw_message)
	if(!client?.ss13tr_active() || !isliving(speaker))
		return raw_message
	var/mob/living/talker = speaker
	if(talker.ss13tr_clean && raw_message == talker.ss13tr_accented)
		return talker.ss13tr_clean
	return raw_message

/mob/living/Hear(message, atom/movable/speaker, datum/language/message_language, raw_message, radio_freq, list/spans, message_mode, original_message)
	return ..(message, speaker, message_language, ss13tr_pick(speaker, raw_message), radio_freq, spans, message_mode, original_message)

/mob/dead/observer/Hear(message, atom/movable/speaker, message_language, raw_message, radio_freq, list/spans, message_mode, original_message)
	return ..(message, speaker, message_language, ss13tr_pick(speaker, raw_message), radio_freq, spans, message_mode, original_message)

// ---------------------------------------------------------------- окна ввода

/// TGUI-окно вместо input(). Метка в тексте говорит переводчику, что по Enter надо перевести и отправить.
/mob/proc/ss13tr_ask(title, multiline = FALSE)
	return tgui_input_text(src, SS13TR_SAY_MARK, title, max_length = MAX_MESSAGE_LEN, multiline = multiline, encode = FALSE)

/mob/say_typing_indicator()
	if(!client?.ss13tr_active())
		return ..()
	display_typing_indicator()
	var/message = ss13tr_ask("say")
	clear_typing_indicator()
	if(!length(message))
		return
	return say_verb(message)

/mob/me_typing_indicator()
	if(!client?.ss13tr_active())
		return ..()
	display_typing_indicator()
	var/message = ss13tr_ask("me")
	clear_typing_indicator()
	if(!length(message))
		return
	return me_verb(message)

/mob/me_big_verb_indicator()
	if(!client?.ss13tr_active())
		return ..()
	display_typing_indicator()
	var/message = ss13tr_ask("me", TRUE)
	clear_typing_indicator()
	if(!length(message))
		return
	return me_big_verb(message)
