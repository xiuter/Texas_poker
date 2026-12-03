extends Control

const Catalog = preload("res://scripts/core/generals.gd")
const Game = preload("res://scripts/core/poker_game.gd")
const Cards = preload("res://scripts/core/cards.gd")
const Evaluator = preload("res://scripts/core/hand_evaluator.gd")
const INK = Color("101d22")
const PANEL = Color("182b30")
const PANEL_LIGHT = Color("20363a")
const GOLD = Color("e6c98c")
const WHITE = Color("ecebe3")
const MUTED = Color("9bb0b0")
const GREEN = Color("65c4ac")
const RED = Color("e89585")
const DEFAULT_DECK = ["four_straight", "black_suits", "two_wild_rank", "replace_board", "replace_self", "ban_straight"]
const DEFAULT_FIXED = ["replace_self"]
const STREETS = ["翻前", "翻牌", "转牌", "河牌"]
const DRAW_KEYS = ["flop", "turn", "river"]
const DEFAULT_DRAW_SETTINGS = {"flop": true, "turn": true, "river": true}

var game: RefCounted
var selected: Array = DEFAULT_DECK.duplicate()
var game_mode = "random"
var lineups: Dictionary = {"random": DEFAULT_DECK.duplicate(), "fixed": DEFAULT_FIXED.duplicate(), "draft": []}
var screen = "deck"
var canvas: Control
var ticker: Timer
var auto_play = true
var fast_play = false
var refresh_pending = false
var help_open = false
var skills_open = false
var settings_open = false
var draw_settings: Dictionary = DEFAULT_DRAW_SETTINGS.duplicate()
var settings_draft: Dictionary = {}
var settings_error = ""
var planning_hand = -1
var planning_street = -1
var planning_order: Array = []
var planning: Dictionary = {}
var notice = ""
var last_phase = ""
var cached_hand_key = ""
var cached_hand: Dictionary = {}

func _ready() -> void:
	_setup_theme()
	_load_deck()
	_load_settings()
	canvas = Control.new()
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(canvas)
	ticker = Timer.new()
	ticker.wait_time = 0.85
	ticker.timeout.connect(_tick)
	add_child(ticker)
	ticker.start()
	_refresh()

func _setup_theme() -> void:
	var font = SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC", "Arial"])
	var theme_value = Theme.new()
	theme_value.default_font = font
	theme_value.default_font_size = 18
	theme_value.set_color("font_color", "Label", WHITE)
	theme_value.set_color("font_color", "Button", WHITE)
	theme_value.set_color("font_hover_color", "Button", GOLD)
	theme_value.set_color("font_disabled_color", "Button", Color("637b7d"))
	theme_value.set_stylebox("normal", "Button", _style(PANEL_LIGHT, Color("395056"), 8))
	theme_value.set_stylebox("hover", "Button", _style(Color("2b4549"), GOLD, 8))
	theme_value.set_stylebox("pressed", "Button", _style(Color("304c4a"), GREEN, 8))
	theme_value.set_stylebox("disabled", "Button", _style(Color("162529"), Color("263a3e"), 8))
	theme_value.set_stylebox("focus", "Button", _style(Color(0,0,0,0), GOLD, 8))
	theme_value.set_stylebox("normal", "OptionButton", _style(PANEL_LIGHT, Color("496064"), 6))
	theme_value.set_color("font_color", "OptionButton", WHITE)
	theme_value.set_color("font_color", "CheckBox", WHITE)
	theme_value.set_stylebox("panel", "TooltipPanel", _style(Color("263b3f"), GOLD, 6))
	theme_value.set_color("font_color", "TooltipLabel", WHITE)
	theme_value.set_font_size("font_size", "TooltipLabel", 17)
	theme = theme_value

func _style(bg: Color, border: Color = Color.TRANSPARENT, radius: int = 12) -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s

func _label(text: String, size: int = 18, color: Color = WHITE, wrap: bool = false) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _button(text: String, callback: Callable, primary: bool = false, width: float = 0) -> Button:
	var b = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 44)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(callback)
	if primary:
		b.add_theme_stylebox_override("normal", _style(GOLD, GOLD, 8))
		b.add_theme_stylebox_override("hover", _style(Color("f3dca7"), WHITE, 8))
		b.add_theme_stylebox_override("pressed", _style(Color("c5a770"), GOLD, 8))
		b.add_theme_color_override("font_color", INK)
		b.add_theme_color_override("font_hover_color", INK)
		b.add_theme_color_override("font_pressed_color", INK)
	return b

func _vbox(separation: int = 10) -> VBoxContainer:
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", separation)
	return v

func _hbox(separation: int = 10) -> HBoxContainer:
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", separation)
	return h

func _panel(bg: Color = PANEL, border: Color = Color("2d4449")) -> PanelContainer:
	var p = PanelContainer.new()
	p.add_theme_stylebox_override("panel", _style(bg, border))
	return p

func _spacer(parent: Control, vertical: bool = false) -> void:
	var s = Control.new()
	if vertical:
		s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(s)

func _queue_refresh() -> void:
	if refresh_pending:
		return
	refresh_pending = true
	call_deferred("_refresh")

func _refresh() -> void:
	refresh_pending = false
	if not is_instance_valid(canvas):
		return
	for child in canvas.get_children():
		canvas.remove_child(child)
		child.queue_free()
	var bg = ColorRect.new()
	bg.color = Color("0d1c21")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(bg)
	var margin = MarginContainer.new()
	margin.name = "Page"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	canvas.add_child(margin)
	var page = _vbox(16)
	margin.add_child(page)
	if screen == "deck":
		_build_deck(page)
	else:
		_build_table(page)
	if settings_open:
		_build_settings()
	elif help_open:
		_build_help()
	elif skills_open and game != null and game.phase == "skill_commit" and game.mode == "random":
		_build_skill_modal()

func _header(parent: Control, subtitle: String) -> HBoxContainer:
	var h = _hbox(18)
	parent.add_child(h)
	var stamp = _panel(Color("8a4138"), Color("b06c56"))
	var sigil = _label("三\n国", 20, Color("ffe7ba"))
	sigil.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stamp.add_child(sigil)
	h.add_child(stamp)
	var title = _vbox(2)
	title.add_child(_label("三国牌局", 29, WHITE))
	title.add_child(_label(subtitle, 16, MUTED))
	h.add_child(title)
	_spacer(h)
	var settings_button = _button("设置", _open_settings, false, 86)
	settings_button.name = "OpenSettings"
	h.add_child(settings_button)
	h.add_child(_button("玩法说明", func(): help_open = true; _queue_refresh(), false, 116))
	return h

func _skill_mode() -> String:
	return str(game.mode) if game != null else game_mode

func _skill_library() -> Array:
	return Catalog.get_all(_skill_mode())

func _skill_data(id: String) -> Dictionary:
	return Catalog.get_by_id(id, _skill_mode())

func _skill_text(id: String) -> String:
	return Catalog.display_effect(id, _skill_mode())

func _build_deck(page: VBoxContainer) -> void:
	_header(page, "技能德州扑克  /  四人单机")
	var intro = _hbox()
	page.add_child(intro)
	var instruction = "每手随机 3 选 1，下注前发动技能" if game_mode == "draft" else ("选择 1 张技能，整场固定使用" if game_mode == "fixed" else "选择 6 张技能牌，组成你的牌组")
	intro.add_child(_label(instruction, 25, GOLD))
	_spacer(intro)
	for mode_id in ["random", "fixed", "draft"]:
		var mode_name: String = {"random": "随机抽取 · 6 张", "fixed": "固定技能 · 1 张", "draft": "随机三选一"}[mode_id]
		var mode_button = _button(mode_name, _switch_mode.bind(mode_id), game_mode == mode_id, 178)
		mode_button.name = "Mode_" + mode_id
		mode_button.tooltip_text = {"random": "组成六张牌库，在开启的公共牌阶段随机抽取。", "fixed": "选定一张技能，每手开局公开所有人的技能，中途不抽取。", "draft": "每手从新版 16 张技能中随机抽 3 张选 1 张；每轮下注前可以发动，按技能限制次数。"}[mode_id]
		intro.add_child(mode_button)
	var body = _hbox(20)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(body)
	var grid = GridContainer.new()
	grid.name = "GeneralGrid"
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	if game_mode == "draft":
		var library_scroll = ScrollContainer.new()
		library_scroll.name = "LibraryScroll"
		library_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		library_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		library_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		body.add_child(library_scroll)
		library_scroll.add_child(grid)
	else:
		body.add_child(grid)
	for general: Dictionary in _skill_library():
		grid.add_child(_draft_card(general))
	var sidebar = _panel()
	sidebar.custom_minimum_size.x = 280
	body.add_child(sidebar)
	var summary = _vbox(12)
	sidebar.add_child(summary)
	summary.add_child(_label("随机三选一" if game_mode == "draft" else ("固定技能" if game_mode == "fixed" else "出战阵容"), 22, GOLD))
	summary.add_child(_label("16 张新版技能" if game_mode == "draft" else "已选择  %d / %d" % [selected.size(), _selection_limit()], 28))
	if game_mode == "draft":
		summary.add_child(_label("此处可浏览全部技能。\n每手发底牌后，随机抽 3 张供你选择，本手只保留 1 张。", 18, WHITE, true))
	for index in range(_selection_limit()):
		var row = _hbox(12)
		row.add_child(_label("%02d" % (index + 1), 16, MUTED))
		if index < selected.size():
			var g: Dictionary = _skill_data(selected[index])
			var effect_label = _label(_skill_text(g.id), 17, WHITE, true)
			effect_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(effect_label)
			row.add_child(_label("被动" if g.type == "passive" else "主动", 15, GREEN if g.type == "passive" else GOLD))
		else:
			row.add_child(_label("等待选择", 18, Color("627b7d")))
		summary.add_child(row)
	_spacer(summary, true)
	var mode_info = "每手重选 · 选定后公开\n被动持续生效\n主动每轮下注前选择\n多数每手 1 次，变点数 2 次" if game_mode == "draft" else ("每人 1 张 · 开局全部公开\n整场沿用，中途不抽技能\n被动从开局生效" if game_mode == "fixed" else "每手最多抽取 %d 张\n被动亮出后生效" % _draw_count(draw_settings))
	summary.add_child(_label(mode_info, 17, MUTED, true))
	if game_mode != "draft":
		summary.add_child(_label("主动在河牌下注后同时提交", 17, MUTED, true))
	summary.add_child(_label("每位玩家 1,000 筹码\n小盲 10  /  大盲 20", 17, MUTED))
	var footer = _hbox(12)
	page.add_child(footer)
	if game_mode != "draft":
		footer.add_child(_button("推荐技能" if game_mode == "fixed" else "推荐阵容", func(): selected = _default_selection(); notice = ""; _save_deck(); _queue_refresh()))
		footer.add_child(_button("清空选择", func(): selected.clear(); notice = ""; _save_deck(); _queue_refresh()))
	var note = _label(notice if not notice.is_empty() else ("无需提前组牌，开始后从随机的 3 张技能中选择。" if game_mode == "draft" else ("点击卡牌切换技能。各模式分别保存选择。" if game_mode == "fixed" else "点击卡牌加入或移出阵容。选择会自动保存。")), 17, MUTED)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(note)
	var start = _button("开始对局   →", start_game, true, 240)
	start.name = "StartGame"
	start.disabled = selected.size() != _selection_limit()
	footer.add_child(start)

func _draft_card(g: Dictionary) -> Button:
	var chosen = game_mode != "draft" and selected.has(g.id)
	var b = Button.new()
	b.name = "General_" + g.id
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(220, 220 if game_mode == "draft" else 174)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = g.description
	b.add_theme_stylebox_override("normal", _style(Color("25413e") if chosen else PANEL, GOLD if chosen else Color("30474c")))
	b.pressed.connect(_toggle_general.bind(g.id))
	var m = MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 15)
	b.add_child(m)
	var v = _vbox(7)
	m.add_child(v)
	var top = _hbox()
	var type_text: String = ("被动 · 持续生效" if g.type == "passive" else "主动 · 每手 %d 次" % g.limit) if game_mode == "draft" else g.faction + "  /  " + ("被动" if g.type == "passive" else "主动")
	top.add_child(_label(type_text, 14, GREEN if g.type == "passive" else GOLD))
	_spacer(top)
	top.add_child(_label("预览" if game_mode == "draft" else ("已入阵" if chosen else "＋"), 15, GOLD if chosen else MUTED))
	v.add_child(top)
	v.add_child(_label(_skill_text(g.id), 22, WHITE, true))
	var description = _label(g.source_text if game_mode == "draft" else g.description, 17, Color("bac9c7"), true)
	description.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(description)
	_ignore_mouse(m)
	return b

func _ignore_mouse(node: Node) -> void:
	if node is Control:
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_mouse(child)

func _toggle_general(id: String) -> void:
	if game_mode == "draft":
		return
	notice = ""
	if selected.has(id):
		selected.erase(id)
	elif game_mode == "fixed":
		selected = [id]
	elif selected.size() < _selection_limit():
		selected.append(id)
	else:
		notice = "牌组已满，请先移出一张技能牌。"
	_save_deck()
	_queue_refresh()

func _selection_limit() -> int:
	return 0 if game_mode == "draft" else (1 if game_mode == "fixed" else 6)

func _default_selection() -> Array:
	return [] if game_mode == "draft" else (DEFAULT_FIXED.duplicate() if game_mode == "fixed" else DEFAULT_DECK.duplicate())

func _switch_mode(mode_id: String) -> void:
	if screen != "deck" or mode_id not in ["random", "fixed", "draft"] or mode_id == game_mode:
		return
	_save_deck()
	game_mode = mode_id
	selected = lineups.get(game_mode, []).duplicate()
	notice = ""
	_save_deck()
	_queue_refresh()

func _clean_selection(saved: Variant, fallback: Array, limit: int) -> Array:
	if not saved is Array:
		return fallback.duplicate()
	var clean: Array = []
	for id: Variant in saved:
		if Catalog.ids().has(id) and not clean.has(id) and clean.size() < limit:
			clean.append(id)
	return clean

func _load_deck() -> void:
	var config = ConfigFile.new()
	config.load("user://lineup.cfg")
	var saved_mode: Variant = config.get_value("lineup", "mode", "random")
	game_mode = saved_mode if saved_mode in ["random", "fixed", "draft"] else "random"
	lineups["random"] = _clean_selection(config.get_value("lineup", "ids", DEFAULT_DECK), DEFAULT_DECK, 6)
	lineups["fixed"] = _clean_selection(config.get_value("fixed", "ids", DEFAULT_FIXED), DEFAULT_FIXED, 1)
	lineups["draft"] = []
	selected = lineups[game_mode].duplicate()

func _save_deck() -> void:
	lineups[game_mode] = selected.duplicate()
	var config = ConfigFile.new()
	config.set_value("lineup", "mode", game_mode)
	config.set_value("lineup", "ids", lineups["random"])
	config.set_value("fixed", "ids", lineups["fixed"])
	config.save("user://lineup.cfg")

func _load_settings() -> void:
	draw_settings = DEFAULT_DRAW_SETTINGS.duplicate()
	var config = ConfigFile.new()
	if config.load("user://settings.cfg") != OK:
		return
	for key: String in DRAW_KEYS:
		var value: Variant = config.get_value("draw_generals", key, true)
		if value is bool:
			draw_settings[key] = value

func _draw_count(settings: Dictionary) -> int:
	var count = 0
	for key: String in DRAW_KEYS:
		if settings.get(key, true):
			count += 1
	return count

func _draw_summary(settings: Dictionary) -> String:
	var parts: Array[String] = []
	for index in range(3):
		parts.append(STREETS[index + 1] + ("抽牌" if settings[DRAW_KEYS[index]] else "不抽牌"))
	return " / ".join(parts)

func _open_settings() -> void:
	settings_draft = draw_settings.duplicate()
	settings_error = ""
	settings_open = true
	_queue_refresh()

func _apply_settings() -> void:
	var config = ConfigFile.new()
	for key: String in DRAW_KEYS:
		config.set_value("draw_generals", key, settings_draft[key])
	if config.save("user://settings.cfg") != OK:
		settings_error = "设置保存失败，请检查用户数据目录是否可写。"
		_queue_refresh()
		return
	draw_settings = settings_draft.duplicate()
	if game != null:
		game.set_draw_settings(draw_settings)
	settings_open = false
	_queue_refresh()

func _build_settings() -> void:
	var fixed_mode: bool = _skill_mode() != "random"
	var v = _modal("设置 · 随机抽取", "仅用于随机抽取模式。固定技能与三选一模式不使用这些抽牌开关。", Vector2(930, 580))
	var stages = [
		["翻牌", "发出最初 3 张公共牌后"],
		["转牌", "增加第 4 张公共牌后"],
		["河牌", "增加第 5 张公共牌后"]
	]
	for index in range(3):
		var key: String = DRAW_KEYS[index]
		var row_panel = _panel(PANEL_LIGHT)
		v.add_child(row_panel)
		var row = _hbox(24)
		row_panel.add_child(row)
		var words = _vbox(3)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.add_child(_label(stages[index][0] + "后抽取技能牌", 22, GOLD))
		words.add_child(_label(stages[index][1] + "，每位未弃牌玩家抽 1 张。", 17, MUTED))
		row.add_child(words)
		var toggle = CheckButton.new()
		toggle.name = "Draw_" + key
		toggle.custom_minimum_size = Vector2(124, 48)
		toggle.button_pressed = settings_draft[key]
		toggle.text = "开启" if settings_draft[key] else "关闭"
		toggle.toggled.connect(func(enabled: bool):
			settings_draft[key] = enabled
			toggle.text = "开启" if enabled else "关闭")
		row.add_child(toggle)
	_spacer(v, true)
	if fixed_mode:
		v.add_child(_label("当前为三选一模式：每手重抽 3 张选 1 张，选定后公开。" if _skill_mode() == "draft" else "当前为固定技能模式：每人 1 张，开局公开，中途不抽牌。", 18, GREEN, true))
		v.add_child(_label("这些开关会保存，供下次选择随机抽取模式时使用。", 18, GOLD, true))
	elif game != null:
		v.add_child(_label("本手设置：" + _draw_summary(game.hand_draw_settings), 18, GREEN, true))
		v.add_child(_label("保存后从下一手生效。本手的抽牌安排保持不变。", 18, GOLD, true))
	else:
		v.add_child(_label("保存后用于接下来开始的对局。", 18, GOLD))
	v.add_child(_label("关闭的阶段不抽牌、不消耗牌库，也不会在后续阶段补抽。\n三个开关默认开启，保存后下次启动仍会保留。", 17, MUTED, true))
	if not settings_error.is_empty():
		v.add_child(_label(settings_error, 17, RED, true))
	var footer = _hbox(12)
	v.add_child(footer)
	footer.add_child(_button("恢复默认", func(): settings_draft = DEFAULT_DRAW_SETTINGS.duplicate(); _queue_refresh(), false, 140))
	_spacer(footer)
	footer.add_child(_button("取消", func(): settings_open = false; _queue_refresh(), false, 100))
	footer.add_child(_button("保存设置", _apply_settings, true, 180))

func start_game(seed_value: int = -1) -> void:
	if selected.size() != _selection_limit():
		return
	_save_deck()
	game = Game.new()
	game.set_draw_settings(draw_settings)
	game.changed.connect(_on_game_changed)
	screen = "table"
	last_phase = ""
	planning_hand = -1
	planning_street = -1
	skills_open = false
	settings_open = false
	notice = ""
	cached_hand_key = ""
	game.start_match(selected, seed_value, game_mode)
	_queue_refresh()

func _on_game_changed() -> void:
	if game.phase == "skill_commit" and (planning_hand != game.hand_number or (game.mode == "draft" and planning_street != game.street)):
		_init_plan()
		skills_open = game.mode == "random" and not game.players[0].folded
	if game.phase != "skill_commit":
		skills_open = false
	last_phase = game.phase
	_queue_refresh()

func _tick() -> void:
	if not auto_play or game == null or screen != "table" or help_open or settings_open:
		return
	if game.phase == "betting" and game.actor != 0:
		game.play_ai_turn()
	elif game.phase == "skill_resolve":
		game.resolve_next_skill()

func _build_table(page: VBoxContainer) -> void:
	var mode_label = "随机三选一" if game.mode == "draft" else ("固定技能 · 1 张" if game.mode == "fixed" else "随机抽取")
	var head = _header(page, "%s  /  第 %02d 手  /  小盲 10 · 大盲 20" % [mode_label, game.hand_number])
	var speed = _button("快速" if fast_play else "常速", func():
		fast_play = not fast_play
		ticker.wait_time = 0.22 if fast_play else 0.85
		_queue_refresh(), false, 76)
	head.add_child(speed)
	head.add_child(_button("重新组牌", _return_to_deck, false, 116))
	var body = _hbox(16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(body)
	var table = _vbox(12)
	table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(table)
	var opponents = _hbox(12)
	table.add_child(opponents)
	for id in [1, 2, 3]:
		opponents.add_child(_seat(id, false))
	table.add_child(_board_panel())
	table.add_child(_seat(0, true))
	_build_sidebar(body)
	_build_actions(page)

func _seat(id: int, hero: bool) -> PanelContainer:
	var p: Dictionary = game.players[id]
	var active: bool = game.phase == "betting" and game.actor == id
	var fixed_skill = _fixed_skill_id()
	var usable: bool = game.mode != "draft" or game.skill_usage_for(0).can_use
	var selectable: bool = not hero and usable and fixed_skill in ["replace_enemy", "ban_straight", "ban_flush", "mimic_hole", "peek_two"] and id in _targets_for(fixed_skill)
	var selected_target: bool = selectable and (id in planning[fixed_skill].get("targets", []) if fixed_skill == "peek_two" else planning[fixed_skill].target == id)
	var panel = _panel(Color("25413e") if selected_target else (Color("1a3335") if hero else PANEL), GOLD if active or selected_target else (GREEN if selectable else Color("355054")))
	if selected_target:
		panel.get_theme_stylebox("panel").set_border_width_all(2)
	panel.name = "Seat%d" % id
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size.y = 174 if not hero else 188
	var v = _vbox(10)
	panel.add_child(v)
	var header = _hbox(8)
	v.add_child(header)
	header.add_child(_label(p.name, 21 if hero else 19, GOLD if active else WHITE))
	if id == game.dealer:
		header.add_child(_label("庄", 15, GOLD))
	if id == game.sb:
		header.add_child(_label("小盲", 14, MUTED))
	if id == game.bb:
		header.add_child(_label("大盲", 14, MUTED))
	_spacer(header)
	header.add_child(_label(str(p.stack), 24 if hero else 22, GOLD))
	var row = _hbox(14)
	v.add_child(row)
	var hole = _hbox(6)
	row.add_child(hole)
	var revealing: bool = game.phase in ["showdown", "match_over"] and game.showdown_revealed and not p.folded
	var result: Dictionary = p.get("result", {})
	var used: Array = result.get("used", [])
	var visible_ranks: Dictionary = game.view_for(0).players[id].get("rank_overrides", {}) if game.mode == "draft" else {}
	for slot in range(p.hole.size()):
		var card: int = p.hole[slot]
		var select_hole: bool = hero and usable and fixed_skill in ["replace_self", "shift_rank"]
		var chosen_hole: bool = select_hole and planning[fixed_skill].slot == slot
		var card_control = _playing_card(card if hero or revealing else -1, 70 if hero else 48, 98 if hero else 68, chosen_hole or (revealing and used.has(card)), visible_ranks.get(card, -1))
		hole.add_child(card_control)
		if select_hole:
			var hint = ("已选择" if chosen_hole else "点击选择") + "第 %d 张底牌 " % (slot + 1) + _visible_card_text(id, card)
			_add_target_button(card_control, "FixedHole_%d" % slot, _choose_fixed_slot.bind(slot), hint)
	if p.hole.is_empty():
		hole.add_child(_label("已离桌", 18, MUTED))
	var details = _vbox(4)
	row.add_child(details)
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var status = "本轮 %d  /  累计 %d" % [p.street_bet, p.total_bet]
	if p.folded:
		status = "已弃牌" if p.stack > 0 else "已离桌"
	elif p.all_in:
		status = "全下  /  累计 %d" % p.total_bet
	elif active:
		status = "正在行动  /  本轮 %d" % p.street_bet
	details.add_child(_label(status, 15, GOLD if active else MUTED))
	if hero:
		var generals_row = _hbox(8)
		details.add_child(generals_row)
		if game.mode != "random":
			for skill: String in p.generals:
				generals_row.add_child(_general_chip(skill, true))
			if p.generals.is_empty():
				var selection_hint = _label("从桌面上的 3 张卡牌中选定本手技能", 18, GOLD, true)
				selection_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				generals_row.add_child(selection_hint)
		for slot in range(3 if game.mode == "random" else 0):
			var skill_index: int = p.general_streets.find(slot + 1)
			if skill_index >= 0:
				generals_row.add_child(_general_chip(p.generals[skill_index], true))
			else:
				var empty = _panel(Color("162a2d"), Color("2e4649"))
				empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				var text: String = STREETS[slot + 1]
				if not game.hand_draw_settings[DRAW_KEYS[slot]]:
					text += " · 不抽牌"
				elif p.folded and game.street >= slot + 1:
					text += " · 未抽取"
				else:
					text += "后抽取"
				empty.add_child(_label(text, 16, Color("607e80"), true))
				generals_row.add_child(empty)
		if not p.folded:
			var hand = _hero_hand()
			var text = "当前最高牌型：" + _hand_summary(hand)
			var current_label = _label(text, 16, GREEN, true)
			current_label.name = "CurrentHand"
			current_label.tooltip_text = "；".join(hand.get("explanation", []))
			current_label.mouse_filter = Control.MOUSE_FILTER_STOP
			details.add_child(current_label)
			if game.mode == "draft" and hand.get("explanation", []).any(func(s): return "当前预览" in s):
				details.add_child(_label("结算时复制目标底牌；当前显示自己的牌型。", 14, MUTED, true))
	else:
		if p.generals.is_empty():
			details.add_child(_label("等待统一公开技能" if game.phase == "skill_selection" else ("已离桌" if game.mode != "random" else ("本手不抽取技能牌" if _draw_count(game.hand_draw_settings) == 0 else "尚未抽到技能牌")), 15, Color("607e80")))
		for general_id: String in p.generals:
			details.add_child(_general_chip(general_id, false))
			if game.mode == "draft" and _skill_data(general_id).type == "active":
				var usage: Dictionary = game.skill_usage_for(id)
				details.add_child(_label("本手剩余 %d / %d 次" % [usage.remaining, usage.limit], 14, MUTED))
		if selectable:
			details.add_child(_label("✓ 已选目标" if selected_target else "点击选择目标", 15, GOLD if selected_target else GREEN))
	var visible_bans: Array = game.view_for(0).players[id].bans if game.mode == "draft" else p.bans
	if not visible_bans.is_empty():
		var bans_text = ""
		if visible_bans.has("ban_five"):
			bans_text = "四条、葫芦、顺子与同花类已封禁"
		if visible_bans.has("straight"):
			bans_text += "顺子封禁  "
		if visible_bans.has("flush"):
			bans_text += "同花封禁"
		details.add_child(_label(bans_text, 14, RED, true))
	if selectable:
		var hint = "选择 %s 为技能目标" % p.name
		for general_id: String in p.generals:
			hint += "\n" + _skill_data(general_id).description
		_add_target_button(panel, "FixedTarget_%d" % id, _choose_fixed_target.bind(id), hint)
	return panel

func _add_target_button(parent: Control, button_name: String, callback: Callable, hint: String) -> void:
	# A button above the entire content catches clicks on skill labels and card faces too.
	var button = _button("", callback)
	button.name = button_name
	button.tooltip_text = hint
	var normal = _style(Color.TRANSPARENT, Color.TRANSPARENT, 8)
	normal.set_border_width_all(0)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", _style(Color(0.5, 0.8, 0.7, 0.08), Color.TRANSPARENT, 8))
	button.add_theme_stylebox_override("pressed", _style(Color(0.5, 0.8, 0.7, 0.15), Color.TRANSPARENT, 8))
	var focus = _style(Color.TRANSPARENT, GOLD, 8)
	focus.expand_margin_left = 4
	focus.expand_margin_right = 4
	focus.expand_margin_top = 4
	focus.expand_margin_bottom = 4
	button.add_theme_stylebox_override("focus", focus)
	parent.add_child(button)

func _general_chip(id: String, large: bool) -> Control:
	var g: Dictionary = _skill_data(id)
	var color = GREEN if g.type == "passive" else GOLD
	if not large:
		var l = _label(("被动 · " if g.type == "passive" else "主动 · ") + _skill_text(id), 15, color, true)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.tooltip_text = g.description
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		return l
	var p = _panel(Color("203e3d"), Color("45635d"))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.tooltip_text = g.description
	var v = _vbox(3)
	p.add_child(v)
	v.add_child(_label(_skill_text(id), 19, color, true))
	var timing_text = "被动 · 持续生效" if g.type == "passive" else "主动 · 最后提交"
	if game != null and game.mode == "draft" and g.type == "active":
		var usage: Dictionary = game.skill_usage_for(0)
		timing_text = "主动 · 下注前 · 本手剩余 %d / %d 次" % [usage.remaining, usage.limit]
	v.add_child(_label(timing_text, 14, MUTED))
	_ignore_mouse(v)
	return p

func _board_panel() -> PanelContainer:
	var p = _panel(Color("143438"), Color("39605e"))
	p.name = "Board"
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size.y = 228
	var v = _vbox(10)
	p.add_child(v)
	if game.phase == "skill_selection":
		_build_skill_choices(v)
		return p
	var steps = _hbox(12)
	steps.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(steps)
	var names = ["翻前", "翻牌", "转牌", "河牌", "摊牌"] if game.mode == "draft" else ["翻前", "翻牌", "转牌", "河牌", "技能", "摊牌"]
	for i in range(names.size()):
		var current = game.street if game.phase == "betting" or (game.mode == "draft" and game.phase in ["skill_commit", "skill_resolve"]) else (4 if game.phase in ["skill_commit", "skill_resolve"] else names.size() - 1)
		steps.add_child(_label(("● " if current == i else "○ ") + names[i], 16, GOLD if current == i else MUTED))
	_spacer(v, true)
	var cards_row = _hbox(12)
	cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(cards_row)
	var hero_result: Dictionary = game.players[0].get("result", {})
	var used: Array = hero_result.get("used", [])
	for slot in range(5):
		var card: int = game.board[slot] if slot < game.board.size() else -2
		var selectable: bool = _fixed_skill_id() == "choose_board_replace" and game.skill_usage_for(0).can_use and card >= 0
		var selected_board: bool = selectable and planning.choose_board_replace.board_slot == slot
		var card_control = _playing_card(card, 76, 104, selected_board or (game.phase == "showdown" and used.has(card)))
		cards_row.add_child(card_control)
		if selectable:
			_add_target_button(card_control, "SkillBoard_%d" % slot, _choose_board_slot.bind(slot), "选择替换这张公共牌")
	var pot = _hbox(12)
	pot.alignment = BoxContainer.ALIGNMENT_CENTER
	var settled: bool = game.phase in ["showdown", "match_over"]
	var pot_amount: int = game.pot
	if settled:
		for payout: Dictionary in game.payouts:
			pot_amount += int(payout.get("amount", 0))
	pot.add_child(_label("已分配", 18, MUTED) if settled else _label("底池", 18, MUTED))
	pot.add_child(_label(str(pot_amount), 28, GOLD))
	if game.phase == "betting":
		pot.add_child(_label("  本轮最高下注  %d" % game.current_bet, 17, MUTED))
	v.add_child(pot)
	_spacer(v, true)
	return p

func _playing_card(id: int, width: float, height: float, highlighted: bool = false, rank_override: int = -1, suit_override: int = -1) -> Control:
	var p = PanelContainer.new()
	p.custom_minimum_size = Vector2(width, height)
	var style = _style(Color("f1ebde") if id >= 0 else Color("1b3e43"), GOLD if highlighted else Color("4a6869"), 7)
	style.content_margin_left = 7
	style.content_margin_right = 7
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.set_border_width_all(3 if highlighted else 1)
	p.add_theme_stylebox_override("panel", style)
	if id >= 0:
		var suit = suit_override if suit_override >= 0 else Cards.suit(id)
		var rank = rank_override if rank_override >= 2 else Cards.rank(id)
		var rank_text = str(rank) if rank < 11 else ["J", "Q", "K", "A"][rank - 11]
		var symbols = ["♠", "♥", "♣", "♦"]
		var color = Color("ad413c") if suit in [1, 3] else Color("1e3539")
		var v = _vbox(0)
		p.add_child(v)
		v.add_child(_label(rank_text, 25 if width >= 70 else 18, color))
		var symbol = _label(symbols[suit], 33 if width >= 70 else 23, color)
		symbol.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		symbol.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(symbol)
	else:
		var back = _label("三\n国" if id == -1 else "·", 18 if id == -1 else 30, Color("72958d") if id == -1 else Color("47696a"))
		back.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		back.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		p.add_child(back)
	return p

func _hero_hand() -> Dictionary:
	if game.mode == "draft":
		return game.current_hand_for(0)
	var hero: Dictionary = game.players[0]
	var key = str(hero.hole) + str(game.board) + str(hero.generals) + str(hero.bans)
	if key != cached_hand_key:
		var passives: Array = []
		for id: String in hero.generals:
			if _skill_data(id).type == "passive":
				passives.append(id)
		cached_hand = Evaluator.evaluate(hero.hole, game.board, passives, hero.bans)
		cached_hand_key = key
	return cached_hand

func _rank_name(rank: int) -> String:
	return str(rank) if rank < 11 else {11: "J", 12: "Q", 13: "K", 14: "A"}.get(rank, str(rank))

func _hand_summary(hand: Dictionary) -> String:
	var name_value: String = hand.get("name", "等待发牌")
	var values: Array = hand.get("value", [])
	if values.size() < 2:
		return name_value
	var rank = _rank_name(values[1])
	match int(hand.get("category", 0)):
		0, 4, 5, 8: return "%s（%s 高）" % [name_value, rank]
		1: return "一对（对 %s）" % rank
		2: return "两对（%s、%s）" % [rank, _rank_name(values[2])]
		3, 7: return "%s（%s）" % [name_value, rank]
		6: return "葫芦（%s 带 %s）" % [rank, _rank_name(values[2])]
	return name_value

func _visible_card_text(player_id: int, card: int) -> String:
	if game.mode != "draft":
		return Cards.text(card)
	var overrides: Dictionary = game.view_for(0).players[player_id].get("rank_overrides", {})
	return ["♠", "♥", "♣", "♦"][Cards.suit(card)] + _rank_name(overrides.get(card, Cards.rank(card)))

func _build_skill_choices(v: VBoxContainer) -> void:
	v.add_child(_label("选择本手技能 · 三选一", 22, GOLD))
	var row = _hbox(12)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(row)
	for id: String in game.skill_choices_for(0):
		var skill = _skill_data(id)
		var choice = _button("", _choose_draft_skill.bind(id))
		choice.name = "DraftChoice_" + id
		choice.custom_minimum_size = Vector2(0, 180)
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choice.size_flags_vertical = Control.SIZE_EXPAND_FILL
		choice.tooltip_text = skill.description
		row.add_child(choice)
		var margin = MarginContainer.new()
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right", "top", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, 12)
		choice.add_child(margin)
		var content = _vbox(6)
		margin.add_child(content)
		var timing = "被动 · 持续生效" if skill.type == "passive" else "主动 · 每手 %d 次" % skill.limit
		content.add_child(_label(timing, 14, GREEN if skill.type == "passive" else GOLD))
		content.add_child(_label(_skill_text(id), 20, WHITE, true))
		content.add_child(_label(skill.source_text, 16, MUTED, true))
		_ignore_mouse(margin)

func _choose_draft_skill(skill: String) -> void:
	if game == null or game.mode != "draft" or game.phase != "skill_selection":
		return
	notice = ""
	if not game.choose_skill(0, skill):
		notice = game.last_error
	_queue_refresh()

func _build_sidebar(parent: HBoxContainer) -> void:
	var side = _panel()
	side.custom_minimum_size.x = 310
	parent.add_child(side)
	var v = _vbox(10)
	side.add_child(v)
	v.add_child(_label("战局记录", 22, GOLD))
	var desc = "每轮下注前，选择发动或保留次数。" if game.mode == "draft" else "四轮下注后，同时暗选技能。"
	if game.phase == "skill_selection":
		desc = "从桌面 3 张技能中选择 1 张。"
	if game.phase == "skill_commit":
		desc = "对手已锁定计划，等待你提交。"
	elif game.phase == "skill_resolve":
		desc = "计划已揭示，正在按座次结算。"
	elif game.phase in ["showdown", "match_over"]:
		desc = "本手已结算，可查看牌型与分池。"
	v.add_child(_label(desc, 16, MUTED, true))
	if game.mode == "draft" and not game.private_notes_for(0).is_empty():
		v.add_child(_label("你的情报 · 仅自己可见", 17, GREEN))
		var intel_scroll = ScrollContainer.new()
		intel_scroll.name = "PrivateIntel"
		intel_scroll.custom_minimum_size.y = 140
		intel_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		v.add_child(intel_scroll)
		var notes = _vbox(6)
		notes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		intel_scroll.add_child(notes)
		for note: String in game.private_notes_for(0):
			notes.add_child(_label(note, 15, GREEN, true))
		intel_scroll.set_deferred("scroll_vertical", 100000)
	if game.phase == "skill_resolve":
		v.add_child(_label("公开技能队列  %d / %d" % [game.resolution_index, game.resolution_queue.size()], 17, GREEN))
		var queue_scroll = ScrollContainer.new()
		queue_scroll.name = "SkillQueue"
		queue_scroll.custom_minimum_size.y = 160
		queue_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		queue_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		v.add_child(queue_scroll)
		var queue_entries = _vbox(8)
		queue_entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		queue_scroll.add_child(queue_entries)
		for index in range(game.resolution_queue.size()):
			var intent: Dictionary = game.resolution_queue[index]
			var prefix = "已结算 " if index < game.resolution_index else ("接下来 " if index == game.resolution_index else "%02d  " % (index + 1))
			var target = ""
			if intent.skill == "peek_two":
				target = " → " + "、".join(intent.get("targets", []).map(func(id): return game.players[id].name))
			elif intent.target >= 0:
				target = " → " + game.players[intent.target].name
			elif intent.skill in ["replace_self", "shift_rank"]:
				target = " → 自己第 %d 张底牌" % (intent.slot + 1)
			elif intent.skill == "choose_board_replace":
				target = " → 第 %d 张公共牌" % (intent.board_slot + 1)
			elif intent.skill == "suit_count":
				target = " → " + ["♠", "♥", "♣", "♦"][intent.suit]
			elif intent.skill == "forecast_board":
				target = " → 下一轮公共牌"
			else:
				target = " → 最高公共牌"
			queue_entries.add_child(_label(prefix + game.players[intent.player_id].name + " · " + _skill_text(intent.skill) + target, 15, GOLD if index == game.resolution_index else MUTED, true))
	var scroll = ScrollContainer.new()
	scroll.name = "LogScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var entries = _vbox(9)
	entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(entries)
	var start: int = maxi(0, game.logs.size() - 50)
	for i in range(start, game.logs.size()):
		var text: String = str(game.logs[i])
		entries.add_child(_label(text, 16, WHITE if i == game.logs.size() - 1 else MUTED, true))
	scroll.set_deferred("scroll_vertical", 100000)
	if game.phase in ["showdown", "match_over"]:
		var details = _button("牌型与分池详情", func(): _build_results(), true)
		details.name = "ShowResults"
		v.add_child(details)

func _build_actions(page: VBoxContainer) -> void:
	var panel = _panel(PANEL, Color("3a5557"))
	panel.name = "ActionBar"
	panel.custom_minimum_size.y = 98
	page.add_child(panel)
	var v = _vbox(7)
	panel.add_child(v)
	var row = _hbox(10)
	v.add_child(row)
	if game.phase == "skill_selection":
		row.add_child(_label("点击桌面技能卡，选定本手技能", 23, GOLD))
		v.add_child(_label(notice if not notice.is_empty() else "可以先查看自己的底牌。所有人选定后统一公开，下一手重新三选一。", 16, MUTED, true))
	elif game.phase == "betting" and game.actor == 0:
		var legal: Dictionary = game.legal_actions()
		row.add_child(_button("弃牌", func(): _act("fold"), false, 94))
		if legal.get("can_check", false):
			row.add_child(_button("过牌", func(): _act("check"), true, 134))
		else:
			row.add_child(_button("跟注 %d" % int(legal.get("call_amount", 0)), func(): _act("call"), true, 134))
		var allin = _button("全下 %d" % game.players[0].stack, func(): _act("all_in"), false, 136)
		allin.disabled = not legal.get("can_all_in", false)
		row.add_child(allin)
		_spacer(row)
		row.add_child(_label("加注至", 17, MUTED))
		var amount = SpinBox.new()
		amount.name = "RaiseAmount"
		amount.custom_minimum_size = Vector2(150, 44)
		amount.min_value = legal.get("min_raise_to", 20)
		amount.max_value = maxi(int(amount.min_value), int(legal.get("max_raise_to", 20)))
		amount.step = 1
		amount.value = amount.min_value
		amount.editable = legal.get("can_raise", false)
		row.add_child(amount)
		var raise_button = _button("加注", func(): _act("raise", int(amount.value)), false, 100)
		raise_button.disabled = not legal.get("can_raise", false)
		row.add_child(raise_button)
		v.add_child(_label(notice if not notice.is_empty() else "轮到你行动。加注金额包含你本轮已经投入的筹码。", 16, RED if not notice.is_empty() else MUTED))
	elif game.phase == "skill_commit":
		if game.mode in ["fixed", "draft"]:
			_build_fixed_skill_actions(v, row)
		else:
			row.add_child(_label("技能暗选", 23, GOLD))
			row.add_child(_label("一次安排技能、目标与顺序，提交后统一揭示。", 18, MUTED))
			_spacer(row)
			row.add_child(_button("选择并提交技能", func(): skills_open = true; _queue_refresh(), true, 220))
			v.add_child(_label("可以不发动任何技能。对手看不到你的提交内容。", 16, MUTED))
	elif game.phase in ["showdown", "match_over"]:
		var message: String = game.final_message if not game.final_message.is_empty() else "本手结算完成"
		if _match_ended():
			message = "一统天下！你赢得了全部筹码。" if game.players[0].stack > 0 else "本场结束，你的筹码已耗尽。"
		var result_label = _label(message, 22, GOLD, true)
		result_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(result_label)
		row.add_child(_button("查看结算", func(): _build_results(), false, 128))
		if _match_ended():
			row.add_child(_button("再战一场", func(): start_game(), true, 180))
		else:
			row.add_child(_button("下一手   →", func(): notice = ""; game.next_hand(), true, 180))
		v.add_child(_label("高亮显示你最终牌型中的有效牌。技能影响与边池分配见结算详情。", 16, MUTED))
	else:
		var waiting = "正在结算武将技能……" if game.phase == "skill_resolve" else "等待 %s 行动……" % game.players[maxi(0, game.actor)].name
		row.add_child(_label(waiting, 22, GOLD))
		_spacer(row)
		var wait_hint = "技能结算完成后进入本轮下注。" if game.phase == "skill_resolve" else "本轮下注进行中，轮到你时可操作。"
		row.add_child(_label("你已弃牌，可继续观战。" if game.players[0].folded else (wait_hint if game.mode == "draft" else "对手底牌保持隐藏，技能将在河牌后结算。"), 17, MUTED))

func _fixed_planning() -> bool:
	return game != null and game.mode in ["fixed", "draft"] and game.phase == "skill_commit" and not game.players[0].folded

func _fixed_skill_id() -> String:
	return str(planning_order[0]) if _fixed_planning() and not planning_order.is_empty() else ""

func _fixed_skill_problem(skill: String) -> String:
	if game.mode == "draft":
		return game.validate_skill_intent(0, _draft_intent(skill))
	if skill == "replace_self" and planning[skill].slot not in [0, 1]:
		return "点击你的左侧或右侧底牌，选择要替换的一张。"
	if skill in ["replace_enemy", "ban_straight", "ban_flush"]:
		var targets = _targets_for(skill)
		if targets.is_empty():
			return "没有可选的对手，本手请跳过技能。"
		if planning[skill].target not in targets:
			return "点击上方玩家区域，选择技能目标。"
	if skill == "remove_board" and game.board.size() <= 3:
		return "公共牌至少保留 3 张，本手无法再移除。"
	return ""

func _choose_fixed_target(id: int) -> void:
	var skill = _fixed_skill_id()
	if skill not in ["replace_enemy", "ban_straight", "ban_flush", "mimic_hole", "peek_two"] or id not in _targets_for(skill):
		return
	if game.mode == "draft" and not game.skill_usage_for(0).can_use:
		return
	if skill == "peek_two":
		if id in planning[skill].targets:
			planning[skill].targets.erase(id)
		elif planning[skill].targets.size() < 2:
			planning[skill].targets.append(id)
		else:
			notice = "已选两名目标，点击已选玩家可取消选择。"
			_queue_refresh()
			return
	else:
		planning[skill].target = id
	notice = ""
	_queue_refresh()

func _choose_fixed_slot(slot: int) -> void:
	var skill = _fixed_skill_id()
	if skill not in ["replace_self", "shift_rank"] or slot < 0 or slot >= game.players[0].hole.size():
		return
	if game.mode == "draft" and not game.skill_usage_for(0).can_use:
		return
	planning[skill].slot = slot
	notice = ""
	_queue_refresh()

func _choose_board_slot(slot: int) -> void:
	if _fixed_skill_id() != "choose_board_replace" or not game.skill_usage_for(0).can_use or slot < 0 or slot >= game.board.size():
		return
	planning.choose_board_replace.board_slot = slot
	notice = ""
	_queue_refresh()

func _choose_suit(suit: int) -> void:
	if _fixed_skill_id() != "suit_count" or not game.skill_usage_for(0).can_use:
		return
	planning.suit_count.suit = suit
	notice = ""
	_queue_refresh()

func _draft_intent(skill: String) -> Dictionary:
	var entry: Dictionary = planning[skill].duplicate(true)
	entry.erase("enabled")
	entry["skill"] = skill
	return entry

func _submit_fixed_skill(skip: bool = false) -> void:
	if not _fixed_planning():
		return
	var skill = _fixed_skill_id()
	if not skip and not skill.is_empty():
		var problem = _fixed_skill_problem(skill)
		if not problem.is_empty():
			notice = problem
			_queue_refresh()
			return
		planning[skill].enabled = true
	_submit_plan(skip or skill.is_empty())

func _build_fixed_skill_actions(v: VBoxContainer, row: HBoxContainer) -> void:
	if not _fixed_planning():
		row.add_child(_label("你已弃牌，等待技能结算。", 22, MUTED))
		return
	var skill = _fixed_skill_id()
	var draft: bool = game.mode == "draft"
	if skill.is_empty():
		row.add_child(_label("被动技能已生效", 23, GREEN))
		_spacer(row)
		var next = _button("进入下注" if draft else "继续结算", _submit_fixed_skill.bind(true), true, 180)
		next.name = "ContinueFixedSkill"
		row.add_child(next)
		v.add_child(_label(notice if not notice.is_empty() else (STREETS[game.street] + "下注前 · 被动持续生效，其他玩家技能结算后开始下注。" if draft else "无需手动发动。继续后统一结算对手的主动技能，再比较牌型。"), 16, MUTED, true))
		return
	var effect = _label(_skill_text(skill), 23, GOLD, true)
	effect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(effect)
	if skill == "suit_count":
		for suit in range(4):
			var suit_button = _button(["♠", "♥", "♣", "♦"][suit], _choose_suit.bind(suit), planning[skill].suit == suit, 46)
			suit_button.name = "SkillSuit_%d" % suit
			suit_button.disabled = not game.skill_usage_for(0).can_use
			row.add_child(suit_button)
	var problem = _fixed_skill_problem(skill)
	var target_text = "尚未选择目标"
	if problem.is_empty():
		if skill in ["replace_self", "shift_rank"]:
			var slot: int = planning[skill].slot
			target_text = "底牌 %d：" % (slot + 1) + _visible_card_text(0, game.players[0].hole[slot])
		elif skill == "peek_two":
			target_text = "目标：" + "、".join(planning[skill].targets.map(func(id): return game.players[id].name))
		elif skill in ["replace_enemy", "ban_straight", "ban_flush", "mimic_hole"]:
			target_text = "目标：" + game.players[planning[skill].target].name
		elif skill == "choose_board_replace":
			target_text = "公共牌：" + Cards.text(game.board[planning[skill].board_slot])
		elif skill == "suit_count":
			target_text = "花色：" + ["♠", "♥", "♣", "♦"][planning[skill].suit]
		elif skill == "forecast_board":
			target_text = "预知下一轮公共牌"
		else:
			target_text = "目标：结算时点数最高的公共牌"
	elif skill == "remove_board":
		target_text = "无法发动"
	elif draft and not game.skill_usage_for(0).can_use:
		target_text = "本手次数已用尽" if game.skill_usage_for(0).remaining == 0 else "本轮无法发动"
	elif skill == "peek_two":
		target_text = "已选目标 %d / 2" % planning[skill].targets.size()
	row.add_child(_label(target_text, 18, GREEN if problem.is_empty() else MUTED))
	var skip = _button("跳过本轮" if draft else "跳过", _submit_fixed_skill.bind(true), false, 110)
	skip.name = "SkipFixedSkill"
	row.add_child(skip)
	var activate = _button("发动技能", _submit_fixed_skill, true, 180)
	activate.name = "ActivateFixedSkill"
	activate.disabled = not problem.is_empty()
	row.add_child(activate)
	var hint = problem if not problem.is_empty() else ("可以点击改选；发动后统一揭示并按座次结算。" if skill in ["replace_self", "replace_enemy", "ban_straight", "ban_flush"] else "点击发动后统一揭示，按结算时的最新牌面执行。")
	if draft:
		var usage: Dictionary = game.skill_usage_for(0)
		hint = "%s下注前 · 本手剩余 %d / %d 次 · %s" % [STREETS[game.street], usage.remaining, usage.limit, hint]
	v.add_child(_label(notice if not notice.is_empty() else hint, 16, RED if not notice.is_empty() else MUTED, true))

func _act(kind: String, amount: int = 0) -> void:
	notice = ""
	if not game.act(kind, amount):
		notice = game.last_error
	_queue_refresh()

func _match_ended() -> bool:
	var alive = 0
	for p: Dictionary in game.players:
		if p.stack > 0:
			alive += 1
	return game.players[0].stack <= 0 or alive <= 1 or game.phase == "match_over"

func _return_to_deck() -> void:
	screen = "deck"
	skills_open = false
	help_open = false
	settings_open = false
	notice = ""
	game = null
	_queue_refresh()

func _init_plan() -> void:
	planning_hand = game.hand_number
	planning_street = game.street
	planning_order.clear()
	planning.clear()
	for id: String in game.players[0].generals:
		if _skill_data(id).type == "active":
			planning_order.append(id)
			var targets = _targets_for(id)
			planning[id] = {"enabled": false, "target": targets[0] if game.mode == "random" and not targets.is_empty() else -1, "slot": 0 if game.mode == "random" else -1}
			if game.mode == "draft":
				planning[id].merge({"targets": [], "board_slot": -1, "suit": -1})

func _targets_for(skill: String) -> Array:
	var targets: Array = []
	for p: Dictionary in game.players:
		if p.id == 0 or p.folded or p.hole.is_empty():
			continue
		if skill == "ban_straight" and p.bans.has("straight"):
			continue
		if skill == "ban_flush" and p.bans.has("flush"):
			continue
		targets.append(p.id)
	return targets

func _modal(title: String, subtitle: String, dimensions: Vector2) -> VBoxContainer:
	var overlay = ColorRect.new()
	overlay.name = "ModalOverlay"
	overlay.color = Color(0.02, 0.06, 0.07, 0.86)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(overlay)
	var centered = CenterContainer.new()
	centered.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(centered)
	var panel = _panel(Color("152b30"), GOLD)
	panel.custom_minimum_size = dimensions
	centered.add_child(panel)
	var content = _vbox(14)
	panel.add_child(content)
	content.add_child(_label(title, 28, GOLD))
	content.add_child(_label(subtitle, 17, MUTED, true))
	return content

func _build_skill_modal() -> void:
	if game.mode != "random":
		return
	var v = _modal("暗选你的技能", "所有玩家同时锁定计划；从庄家左侧开始，按座次结算每人的整套技能。", Vector2(980, 580))
	var preview = _hbox(20)
	v.add_child(preview)
	preview.add_child(_label("你的底牌  " + "  ".join(game.players[0].hole.map(func(c): return Cards.text(c))), 18, GREEN))
	preview.add_child(_label("当前牌型  " + str(_hero_hand().get("name", "")), 18, GOLD))
	if planning_order.is_empty():
		v.add_child(_label("本手没有可用的主动技能，无需选择。\n点击下方按钮进入统一结算。", 22, WHITE, true))
	for index in range(planning_order.size()):
		var id: String = planning_order[index]
		var g: Dictionary = _skill_data(id)
		var entry = _panel(PANEL_LIGHT)
		v.add_child(entry)
		var item = _vbox(6)
		entry.add_child(item)
		var row = _hbox(12)
		item.add_child(row)
		row.add_child(_label(str(index + 1).pad_zeros(2), 19, MUTED))
		var check = CheckBox.new()
		check.name = "Use_" + id
		check.text = _skill_text(id)
		check.custom_minimum_size.x = 330
		check.button_pressed = planning[id].enabled
		var targets = _targets_for(id)
		check.disabled = (id == "remove_board" and game.board.size() <= 3) or (id in ["replace_enemy", "ban_straight", "ban_flush"] and targets.is_empty())
		check.toggled.connect(func(enabled: bool): planning[id].enabled = enabled)
		row.add_child(check)
		if id == "replace_self":
			var options = OptionButton.new()
			options.custom_minimum_size = Vector2(240, 40)
			for slot in range(2):
				options.add_item(("左侧 " if slot == 0 else "右侧 ") + Cards.text(game.players[0].hole[slot]), slot)
			options.select(planning[id].slot)
			options.item_selected.connect(func(slot: int): planning[id].slot = slot)
			row.add_child(options)
		elif id in ["replace_enemy", "ban_straight", "ban_flush"]:
			var options = OptionButton.new()
			options.custom_minimum_size = Vector2(240, 40)
			for target: int in targets:
				options.add_item(game.players[target].name, target)
				if target == planning[id].target:
					options.select(options.item_count - 1)
			options.item_selected.connect(func(option_index: int): planning[id].target = options.get_item_id(option_index))
			row.add_child(options)
		else:
			row.add_child(_label("目标：结算时最大的公共牌", 17, MUTED))
		_spacer(row)
		if planning_order.size() > 1:
			var up = _button("↑", _move_plan.bind(index, -1), false, 42)
			up.disabled = index == 0
			row.add_child(up)
			var down = _button("↓", _move_plan.bind(index, 1), false, 42)
			down.disabled = index == planning_order.size() - 1
			row.add_child(down)
		item.add_child(_label(g.description, 17, MUTED, true))
	_spacer(v, true)
	v.add_child(_label(("勾选要发动的技能并选择目标。" if game.mode == "fixed" else "勾选要发动的技能；用箭头调整顺序。") + "提交后不能根据结算结果补选。\n若前序技能使后续操作失效，该技能会跳过并耗用。", 17, MUTED, true))
	if not notice.is_empty():
		v.add_child(_label(notice, 17, RED))
	var footer = _hbox(12)
	v.add_child(footer)
	footer.add_child(_button("查看牌桌", func(): skills_open = false; _queue_refresh(), false, 140))
	_spacer(footer)
	footer.add_child(_button("全部跳过", func(): _submit_plan(true), false, 140))
	footer.add_child(_button("锁定并提交", func(): _submit_plan(false), true, 220))

func _move_plan(index: int, delta: int) -> void:
	var id: Variant = planning_order[index]
	planning_order.remove_at(index)
	planning_order.insert(index + delta, id)
	_queue_refresh()

func _submit_plan(skip_all: bool) -> void:
	var intents: Array = []
	if not skip_all:
		for id: String in planning_order:
			if planning[id].enabled:
				if game.mode == "draft":
					intents.append(_draft_intent(id))
				else:
					intents.append({"skill": id, "target": planning[id].target if id in ["replace_enemy", "ban_straight", "ban_flush"] else -1, "slot": planning[id].slot if id == "replace_self" else -1})
	notice = ""
	if not game.submit_skill_plan(0, intents):
		notice = game.last_error
	_queue_refresh()

func _build_results() -> void:
	var v = _modal("本手结算", "按最终有效牌型比较。四张顺子与四张同花顺不比较补足的第五张牌。", Vector2(1040, 670))
	var scroll = ScrollContainer.new()
	scroll.custom_minimum_size.y = 480
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list = _vbox(14)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for p: Dictionary in game.players:
		if p.hole.is_empty():
			continue
		var entry = _panel()
		list.add_child(entry)
		var row = _hbox(18)
		entry.add_child(row)
		var who = _vbox(6)
		who.custom_minimum_size.x = 130
		who.add_child(_label(p.name, 22, GOLD))
		who.add_child(_label("筹码 %d" % p.stack, 17, MUTED))
		row.add_child(who)
		if p.folded:
			row.add_child(_label("已弃牌 · 不参与摊牌", 18, MUTED))
			continue
		var result: Dictionary = p.get("result", {})
		var details = _vbox(6)
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(details)
		details.add_child(_label(_hand_summary(result) if not result.is_empty() else "无需摊牌", 23, GREEN))
		var line = _hbox(8)
		details.add_child(line)
		for card: int in result.get("used", []):
			var effective: Array = result.get("effective", []).filter(func(value): return value.id == card)
			var effective_card: Dictionary = effective[0] if not effective.is_empty() else {}
			var display_card = _playing_card(card, 48, 68, true, effective_card.get("rank", -1), effective_card.get("suit", -1))
			display_card.tooltip_text = "实体牌：" + Cards.text(card) + "；此处显示牌型计算采用的点数与花色。"
			line.add_child(display_card)
		if result.get("used", []).size() == 4:
			var remainder: Array = p.hole + game.board
			remainder = remainder.filter(func(card): return not result.used.has(card))
			remainder.sort_custom(func(a, b): return Cards.rank(a) > Cards.rank(b))
			if not remainder.is_empty():
				var filler = _playing_card(remainder[0], 48, 68, false)
				filler.modulate.a = 0.45
				filler.tooltip_text = "补足第五张，不参与顺子比较"
				line.add_child(filler)
		var explanation: Array = result.get("explanation", [])
		if not explanation.is_empty():
			details.add_child(_label("；".join(explanation), 16, MUTED, true))
		if result.get("used", []).size() == 4:
			details.add_child(_label("由高亮的四张牌组成，第五张不参与比较。", 16, MUTED))
	list.add_child(_label("分池记录", 21, GOLD))
	for payout: Variant in game.payouts:
		list.add_child(_label(_payout_text(payout), 17, WHITE, true))
	if game.payouts.is_empty():
		list.add_child(_label(game.final_message, 18, WHITE, true))
	v.add_child(_button("返回牌桌", _queue_refresh, true, 180))

func _payout_text(payout: Variant) -> String:
	if payout is String:
		return payout
	if payout is Dictionary:
		if payout.has("text"):
			return payout.text
		if payout.has("winners"):
			var names: Array = []
			for id: Variant in payout.winners:
				if id is int or id is float:
					names.append(game.players[int(id)].name)
				else:
					names.append(str(id))
			var allocations: Array = []
			for id: Variant in payout.get("shares", {}):
				allocations.append("%s +%d" % [game.players[int(id)].name, int(payout.shares[id])])
			return "%s  %s 筹码 → %s" % [payout.get("label", "底池"), str(payout.get("amount", "")), "；".join(allocations) if not allocations.is_empty() else "、".join(names)]
	return str(payout)

func _build_help() -> void:
	var v = _modal("玩法说明", "三种技能模式，使用相同的德州扑克下注与分池规则。", Vector2(960, 730))
	var sections = [
		["01  随机三选一 · 新版 16 技能", "每手发底牌后，从随机 3 张中选 1 张，全部选定后公开。每轮下注前可发动或跳过；主动每手限 1 次，底牌随机 ±1 限 2 次。直接点击底牌、公共牌或对手选择目标。查看牌与花色数量的结果只显示在自己的情报区。"],
		["02  原有两种模式", "随机抽取：赛前选 6 张，翻牌、转牌、河牌后按设置抽 1 张。固定技能：赛前选 1 张，每手开局公开，整场沿用。两者保留原有 12 技能，主动在河牌下注后统一提交，每手限 1 次。切换模式需返回重新组牌。"],
		["03  下注与提交", "每人 1,000 筹码，盲注 10 / 20。两张底牌，公共牌分 3、1、1 张发出，共四轮下注。技能同时暗选，全部锁定后从庄家左侧开始顺序执行。按最新牌面结算，失效也耗用。全下仍可参与技能；只剩一名未弃牌者立即获胜。"],
		["04  被动与最高牌型", "自己的最高牌型随牌面和被动实时更新。四张顺子或同花顺与五张版本按最高点比较，普通同花仍需五张。新版封禁也包含四张顺子及同花顺，持有者弃牌后解除。翻牌轮全下可触发第三张底牌；过牌换牌在每次过牌后生效。"]
	]
	for section: Array in sections:
		v.add_child(_label(section[0], 21, GREEN))
		v.add_child(_label(section[1], 18, WHITE, true))
	_spacer(v, true)
	v.add_child(_button("返回游戏", func(): help_open = false; _queue_refresh(), true, 180))

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if settings_open:
			settings_open = false
			_queue_refresh()
			return
		help_open = false
		skills_open = false
		_queue_refresh()
