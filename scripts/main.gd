extends Control
## Root of the game: owns the screen stack, the modal layer and toasts.

const SCREENS := {
	"menu": preload("res://scripts/screens/main_menu.gd"),
	"info": preload("res://scripts/screens/info_screen.gd"),
	"settings": preload("res://scripts/screens/settings_screen.gd"),
	"hall": preload("res://scripts/screens/hall_of_fame.gd"),
	"managers": preload("res://scripts/screens/manager_select.gd"),
	"city": preload("res://scripts/screens/city_select.gd"),
	"practice_setup": preload("res://scripts/screens/practice_select.gd"),
	"recruit": preload("res://scripts/screens/recruit_screen.gd"),
	"naming": preload("res://scripts/screens/band_name_screen.gd"),
	"hq": preload("res://scripts/screens/hq_screen.gd"),
	"end": preload("res://scripts/screens/end_screen.gd"),
}

var screen_layer: Control
var modal_layer: Control
var toast_box: VBoxContainer
var current: Control
var current_name := ""
var _modals: Array = []
var _rotate_overlay: Control
var _resize_timer: Timer
var _touch_start := Vector2.ZERO
var _touch_ms := 0
var _last_tip := ""
var _last_tip_ms := 0


func _ready() -> void:
	# Desktop windows only: a browser canvas or a phone screen is the size it
	# is, and a minimum bigger than that would cut off the right-hand side.
	# Set before fitting, so a small screen's window is centred at its final size.
	if not (OS.has_feature("mobile") or OS.has_feature("web")):
		get_tree().root.min_size = Vector2i(960, 540)
	_fit_window()
	theme = UITheme.get_theme()
	var bg := ColorRect.new()
	bg.color = UITheme.BG
	add_child(UI.full_rect(bg))
	screen_layer = UI.full_rect(Control.new())
	screen_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen_layer)
	modal_layer = UI.full_rect(Control.new())
	modal_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(modal_layer)
	toast_box = VBoxContainer.new()
	toast_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	toast_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	toast_box.offset_bottom = -96
	toast_box.alignment = BoxContainer.ALIGNMENT_END
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast_box)
	Game.toast.connect(show_toast)
	get_tree().set_auto_accept_quit(false)
	# Layouts pick their columns from the screen size when they're built, so
	# rebuild once the window stops changing size.
	_resize_timer = Timer.new()
	_resize_timer.one_shot = true
	_resize_timer.wait_time = 0.25
	_resize_timer.timeout.connect(_on_resized)
	add_child(_resize_timer)
	get_viewport().size_changed.connect(_resize_timer.start)
	_update_rotate_overlay()
	if not AutoTest.maybe_run(self):
		show_screen("menu")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		Game.quit_to_menu()
		get_tree().quit()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		# Phones can kill a backgrounded app at any time: save while we can.
		# Browsers never send a close request, so on the web this is the only
		# chance to save before the tab goes, even with autosave off. Only if
		# something changed: a browser sends this on every tab switch.
		if Game.has_unsaved_changes() and (Settings.autosave or OS.has_feature("web")):
			Game.save_game()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_back()


## Touch screens have no hover, so tooltips never show there. A short tap on
## something with a tooltip shows it as a toast instead (buttons are left
## alone: a tap on one does what the button does).
func _input(event: InputEvent) -> void:
	if not (event is InputEventScreenTouch) or event.index != 0:
		return
	if event.pressed:
		_touch_start = event.position
		_touch_ms = Time.get_ticks_msec()
	elif event.position.distance_to(_touch_start) < 20.0 and Time.get_ticks_msec() - _touch_ms < 600:
		_show_tapped_tooltip.call_deferred(event.position)


func _show_tapped_tooltip(pos: Vector2) -> void:
	var c := _control_at(self, pos)
	while c != null and c != self:
		if c is BaseButton:
			return
		if c.tooltip_text != "":
			# Not the same tip again while it's still on screen.
			if c.tooltip_text != _last_tip or Time.get_ticks_msec() - _last_tip_ms > 3000:
				_last_tip = c.tooltip_text
				_last_tip_ms = Time.get_ticks_msec()
				show_toast(c.tooltip_text, "info")
			return
		c = c.get_parent() as Control


## The front-most control at `pos` that takes the mouse, as the GUI would
## pick it (children are drawn over their parents, later siblings over
## earlier ones; nothing outside a clipping parent counts).
func _control_at(n: Node, pos: Vector2) -> Control:
	if n is Control:
		var ctl := n as Control
		if not ctl.visible or (ctl.clip_contents and not ctl.get_global_rect().has_point(pos)):
			return null
	for i in range(n.get_child_count() - 1, -1, -1):
		var hit := _control_at(n.get_child(i), pos)
		if hit:
			return hit
	if n is Control and (n as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE and (n as Control).get_global_rect().has_point(pos):
		return n
	return null


func _on_resized() -> void:
	_update_rotate_overlay()
	if current and current.has_method("on_resize"):
		current.on_resize()


## The layout needs a landscape screen. Phone apps are locked to landscape,
## but a browser can't be, so a phone held upright gets asked to turn.
func _update_rotate_overlay() -> void:
	var vp := get_viewport_rect().size
	var want := OS.has_feature("web") and Settings.is_phone() and vp.y > vp.x
	if want == (_rotate_overlay != null):
		return
	if not want:
		_rotate_overlay.queue_free()
		_rotate_overlay = null
		return
	_rotate_overlay = _build_rotate_overlay()
	add_child(_rotate_overlay)


func _build_rotate_overlay() -> Control:
	var o := UI.full_rect(ColorRect.new())
	(o as ColorRect).color = UITheme.BG
	o.mouse_filter = Control.MOUSE_FILTER_STOP
	var c := UI.full_rect(CenterContainer.new())
	var v := UI.vbox(24)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var icon := Icons.make("swap", 120, UITheme.GOLD)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(icon)
	var t := UI.label("Turn your phone sideways", "H1")
	t.add_theme_font_size_override("font_size", 96)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := UI.label("Band Manager 27 is played in landscape.", "BodyMuted")
	s.add_theme_font_size_override("font_size", 48)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	c.add_child(v)
	o.add_child(c)
	return o


## Android back button / Escape: close a dismissable modal, else go back.
func _on_back() -> void:
	if not _modals.is_empty():
		var top: Control = _modals.back()
		if top.get_meta("dismissable", false):
			close_modal(top)
		return
	if current and current.has_method("on_back"):
		current.on_back()


func show_screen(name: String, args: Dictionary = {}) -> void:
	close_all_modals()
	if current:
		current.queue_free()
	var s: Control = SCREENS[name].new()
	s.set("main", self)
	s.set("args", args)
	current = s
	current_name = name
	screen_layer.add_child(UI.full_rect(s))


# ------------------------------------------------------------------ modals

## Shows content in a centred, scrollable modal card. Returns the modal node
## (pass it to close_modal).
func open_modal(content: Control, width: float = 640.0, dismissable: bool = false, variation: String = "Modal") -> Control:
	var wrap := UI.full_rect(Control.new())
	wrap.set_meta("dismissable", dismissable)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.03, 0.78)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	wrap.add_child(UI.full_rect(dim))
	if dismissable:
		dim.gui_input.connect(func(e):
			# Only a tap or a left click: not the wheel, not a right click.
			if (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT) or (e is InputEventScreenTouch and e.pressed):
				close_modal(wrap))
	var center := UI.full_rect(CenterContainer.new())
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(center)
	var vp := get_viewport_rect().size
	var w := minf(width, vp.x - 32.0)
	var panel := UI.panel(variation)
	var pad := 56.0 if variation == "Modal" else 68.0
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.custom_minimum_size.x = w - pad
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	UI.scroll_hints(scroll)
	panel.add_child(scroll)
	panel.custom_minimum_size.x = w
	center.add_child(panel)
	var fit := func():
		if not is_instance_valid(scroll):
			return
		var max_h := get_viewport_rect().size.y - 72.0
		scroll.custom_minimum_size.y = minf(content.get_combined_minimum_size().y, max_h)
	content.minimum_size_changed.connect(fit)
	fit.call_deferred()
	modal_layer.add_child(wrap)
	_modals.append(wrap)
	if not Settings.reduce_effects:
		panel.pivot_offset = panel.size * 0.5
		panel.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(panel, "modulate:a", 1.0, 0.12)
	return wrap


## Closes the modal that holds `node`: the content passed to open_modal (or
## anything inside it), or what open_modal returned. Modal buttons pass their
## content, which exists before the buttons do. Null closes the top modal.
## Returns false if that modal was already closed, so a double tap in one
## frame does nothing the second time.
func close_modal(node: Control) -> bool:
	var wrap := _modal_of(node)
	if wrap == null:
		return false
	_modals.erase(wrap)
	# Freed at the end of the frame; hidden now so it takes no more taps.
	wrap.hide()
	wrap.queue_free()
	return true


## True while the modal holding `node` is open.
func is_modal_open(node: Control) -> bool:
	return node != null and _modal_of(node) != null


func _modal_of(node: Control) -> Control:
	if not is_instance_valid(node):
		if node != null or _modals.is_empty():
			return null   # freed: long closed
		return _modals.back()
	var n: Node = node
	while n != null:
		if n in _modals:
			return n
		n = n.get_parent()
	return null


func close_all_modals() -> void:
	for m in _modals:
		if is_instance_valid(m):
			m.hide()
			m.queue_free()
	_modals.clear()


func has_modal() -> bool:
	return not _modals.is_empty()


## Simple confirm dialog.
func confirm(title: String, text: String, ok_text: String, on_ok: Callable, icon: String = "alert", ok_variation: String = "Primary") -> void:
	var v := UI.vbox(16)
	var h := UI.hbox(12)
	h.add_child(Icons.make(icon, 30, UITheme.GOLD))
	h.add_child(UI.label(title, "H2"))
	v.add_child(h)
	v.add_child(UI.rich(text))
	var row := UI.hbox(12)
	row.add_child(UI.spacer())
	row.add_child(UI.button("Cancel", "x", "", func(): close_modal(v)))
	var ok := UI.button(ok_text, "check", ok_variation, func():
		if close_modal(v):
			on_ok.call())
	if ok_variation == "Primary":
		ok.add_theme_font_size_override("font_size", 24)
	row.add_child(ok)
	v.add_child(row)
	open_modal(v, 560, true)


## A message that fades out after a while: longer messages stay up longer
## (or pass duration in seconds).
func show_toast(text: String, kind: String = "info", duration: float = -1.0) -> void:
	var p := PanelContainer.new()
	var col := UI.kind_color(kind)
	p.add_theme_stylebox_override("panel", UITheme.box(Color("#24242c"), 10, col, 1, 16, 10))
	var h := UI.hbox(10)
	h.add_child(Icons.make("alert" if kind == "bad" else "check" if kind == "good" else "info", 18, col))
	var l := UI.label(text, "Body", null, true)
	l.custom_minimum_size.x = minf(560.0, 18.0 + text.length() * 9.0)
	h.add_child(l)
	p.add_child(h)
	# Toasts must never swallow taps meant for what's underneath them.
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	toast_box.add_child(p)
	var tw := create_tween()
	if duration < 0.0:
		duration = clampf(1.6 + text.length() * 0.04, 2.4, 6.0)
	tw.tween_interval(duration)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)


## The desktop window opens at 1600x1200 (4:3). On screens too small for
## that, shrink it to fit (keeping the shape) and centre it.
func _fit_window() -> void:
	if OS.has_feature("mobile") or OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	var win := get_window()
	if win.mode != Window.MODE_WINDOWED:
		return
	var usable := DisplayServer.screen_get_usable_rect(win.current_screen)
	if usable.size.x <= 0 or usable.size.y <= 0:
		return
	var k := minf(1.0, minf(usable.size.x * 0.95 / win.size.x, usable.size.y * 0.92 / win.size.y))
	if k < 1.0:
		win.size = Vector2i(int(win.size.x * k), int(win.size.y * k))
	win.position = usable.position + (usable.size - win.size) / 2
