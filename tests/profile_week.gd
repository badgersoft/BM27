extends Node
## Profiles the weekly tick phase by phase in a late-career game, plus
## autosave and the HQ refresh cost. Run:
##   godot --headless --path . res://tests/profile_week.tscn -- --warmup=400 --weeks=100

var warmup := 400
var weeks := 100


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--warmup="):
			warmup = int(a.get_slice("=", 1))
		elif a.begins_with("--weeks="):
			weeks = int(a.get_slice("=", 1))
	Settings.set_meta("no_save", true)
	Settings.autosave = false
	await get_tree().process_frame
	seed(7)
	Game.new_game()
	Game.choose_manager(Game.manager_choices[0])
	var bot := AutoPlayer.new()
	bot.setup_band(0)
	for i in warmup:
		bot.play_week()
	print("warmed up to %s, fame %.0f, fans %s, engaged %d" % [U.date_label(Game.week), Game.fame(), U.num(Game.true_fans), Game.public.count_at_least(Public.LISTENER)])
	var t := {}
	var add := func(k: String, us: int): t[k] = int(t.get(k, 0)) + us
	for i in weeks:
		bot.bot_week()
		var rep := {"week": Game.week, "lines": [], "funds0": Game.funds, "fans0": Game.true_fans,
			"listeners0": Game.listeners, "fame0": Game.fame(), "skill_gains": {}}
		var s := Time.get_ticks_usec()
		WeekSim._pay_rent(rep); WeekSim._apply_focus(rep); WeekSim._train(rep)
		add.call("rent+focus+train", Time.get_ticks_usec() - s); s = Time.get_ticks_usec()
		WeekSim._organic_fans(rep)
		add.call("organic_fans (Public.step)", Time.get_ticks_usec() - s); s = Time.get_ticks_usec()
		Charts.weekly_update(true, rep)
		add.call("charts", Time.get_ticks_usec() - s); s = Time.get_ticks_usec()
		WeekSim._happiness(rep); WeekSim._member_fame(rep); WeekSim._birthdays(rep)
		add.call("happiness+fame", Time.get_ticks_usec() - s); s = Time.get_ticks_usec()
		if U.date(Game.week).week_of_month == 4:
			WeekSim._resolve_month_gig(rep)
		add.call("month gig", Time.get_ticks_usec() - s); s = Time.get_ticks_usec()
		Events.roll_weekly(rep)
		if Game.week % 2 == 0:
			Events.queue_news()
		add.call("events+news", Time.get_ticks_usec() - s); s = Time.get_ticks_usec()
		WeekSim._drift_world()
		Game.week += 1
		if U.date(Game.week).week_of_month == 1:
			WeekSim.generate_gig_offers()
			WeekSim._monthly_trends()
		add.call("gig offers+trends", Time.get_ticks_usec() - s); s = Time.get_ticks_usec()
		WeekSim._pending_album(rep); WeekSim._track_peaks(); WeekSim._check_endings()
		Game.report = rep
		add.call("album+peaks+endings", Time.get_ticks_usec() - s); s = Time.get_ticks_usec()
		Game.save_game()
		add.call("autosave", Time.get_ticks_usec() - s); s = Time.get_ticks_usec()
		while Game.has_events():
			bot.bot_event(Game.pop_event())
		add.call("events resolved (bot)", Time.get_ticks_usec() - s)
	var total := 0
	for k in t:
		total += t[k]
	print("\nPer-week average over %d weeks (ms):" % weeks)
	for k in t:
		print("  %-28s %7.2f  (%4.1f%%)" % [k, t[k] / 1000.0 / weeks, 100.0 * t[k] / total])
	print("  %-28s %7.2f" % ["TOTAL", total / 1000.0 / weeks])
	# Things the UI calls a lot.
	var s2 := Time.get_ticks_usec()
	for i in 20:
		Game.public.top_fans(25)
	print("\nPublic.top_fans(25): %.2f ms" % ((Time.get_ticks_usec() - s2) / 1000.0 / 20))
	s2 = Time.get_ticks_usec()
	for i in 20:
		Game.public.demographics(Public.REGULAR)
	print("Public.demographics: %.2f ms" % ((Time.get_ticks_usec() - s2) / 1000.0 / 20))
	s2 = Time.get_ticks_usec()
	for i in 20:
		for c in Game.public.cities.size():
			Game.public.city_counts(c)
	print("city_counts x all cities: %.2f ms" % ((Time.get_ticks_usec() - s2) / 1000.0 / 20))
	s2 = Time.get_ticks_usec()
	for i in 20:
		Charts.titles_in_use()
	print("Charts.titles_in_use(): %.2f ms (%d titles)" % [(Time.get_ticks_usec() - s2) / 1000.0 / 20, Charts.titles_in_use().size()])
	s2 = Time.get_ticks_usec()
	for i in 20:
		for idx in Data.gigs.size():
			Game.estimate_attendance(idx)
	print("estimate_attendance x15 venues: %.2f ms" % ((Time.get_ticks_usec() - s2) / 1000.0 / 20))
	s2 = Time.get_ticks_usec()
	for i in 10:
		JSON.stringify(Game.public.to_dict())
	print("Public.to_dict+stringify: %.2f ms" % ((Time.get_ticks_usec() - s2) / 1000.0 / 10))
	get_tree().quit(0)
