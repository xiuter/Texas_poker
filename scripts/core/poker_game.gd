class_name PokerGame
extends RefCounted

## All game rules live here. Card ids are immutable physical cards (0..51).
## UI callers submit actions; AI callers receive the same redacted view as a player.
signal changed

const Evaluator = preload("res://scripts/core/hand_evaluator.gd")
const Catalog = preload("res://scripts/core/generals.gd")
const SMALL_BLIND := 10
const BIG_BLIND := 20
const STARTING_STACK := 1000
const MODE_RANDOM := "random"
const MODE_FIXED := "fixed"
const MODE_DRAFT := "draft"
const FIXED_SKILL_COUNT := 1
const FIXED_AI_DECKS := [["black_suits"], ["replace_enemy"], ["ban_flush"]]
const ACTIVE_SKILLS := ["replace_board", "remove_board", "replace_self", "replace_enemy", "ban_straight", "ban_flush"]
const DRAFT_ACTIVE_SKILLS := ["mimic_hole", "forecast_board", "suit_count", "choose_board_replace", "peek_two", "replace_self", "replace_enemy", "shift_rank"]

var mode := MODE_RANDOM
var players: Array = []
var board: Array = []
var dealer := -1
var sb := -1
var bb := -1
var actor := -1
var pot := 0
var current_bet := 0
var min_raise := BIG_BLIND
var hand_number := 0
var street := 0
var phase := "match_over"
var logs: Array[String] = []
var last_error := ""
var resolution_queue: Array = []
var resolution_index := 0
var payouts: Array = []
var final_message := ""
var showdown_revealed := false
var seed_used := 0
var draw_settings: Dictionary = {"flop": true, "turn": true, "river": true}
var hand_draw_settings: Dictionary = {"flop": true, "turn": true, "river": true}
var rank_overrides: Dictionary = {}

var _rng := RandomNumberGenerator.new()
var _deck: Array = []
var _discard: Array = []
var _pending: Array = []
var _acted_at: Array = []
var _skill_plans: Dictionary = {}
var _auto_ai_skills := true
var _draft_offers: Dictionary = {}
var _draft_selected: Dictionary = {}
var _draft_usage: Dictionary = {}
var _private_notes: Dictionary = {}
var _reserved_board: Dictionary = {}
var _mimic_targets: Dictionary = {}

func set_draw_settings(settings: Dictionary) -> bool:
	if settings.size() != 3:
		return _fail("抽牌设置需要包含翻牌、转牌和河牌三个开关。")
	for key in ["flop", "turn", "river"]:
		if not settings.has(key) or not settings[key] is bool:
			return _fail("抽牌设置的三个开关必须是布尔值。")
	draw_settings = settings.duplicate()
	last_error = ""
	changed.emit()
	return true

func start_match(selected_deck: Array, seed_value: int = -1, selected_mode: String = MODE_RANDOM) -> void:
	last_error = ""
	if selected_mode not in [MODE_RANDOM, MODE_FIXED, MODE_DRAFT]:
		last_error = "请选择随机抽取、固定技能或三选一模式。"
		changed.emit()
		return
	var chosen: Array = []
	for skill in selected_deck:
		if skill in Catalog.ids() and skill not in chosen:
			chosen.append(skill)
	var required_count: int = 0 if selected_mode == MODE_DRAFT else (FIXED_SKILL_COUNT if selected_mode == MODE_FIXED else 6)
	if selected_mode == MODE_DRAFT and not selected_deck.is_empty():
		last_error = "三选一模式无需赛前组牌。"
		changed.emit()
		return
	if chosen.size() != required_count or (selected_mode == MODE_FIXED and selected_deck.size() != FIXED_SKILL_COUNT):
		last_error = "固定技能模式请选择一张技能牌。" if selected_mode == MODE_FIXED else "请选择六张不同的武将牌。"
		changed.emit()
		return
	mode = selected_mode
	if seed_value < 0:
		_rng.randomize()
	else:
		_rng.seed = seed_value
	seed_used = _rng.seed
	players.clear()
	logs.clear()
	board.clear()
	dealer = -1
	hand_number = 0
	pot = 0
	var names := ["你", "机器人1", "机器人2", "机器人3"]
	for i in range(4):
		var general_deck: Array = chosen.duplicate()
		if i != 0 and mode != MODE_DRAFT:
			if mode == MODE_FIXED:
				general_deck = FIXED_AI_DECKS[i - 1].duplicate()
			else:
				general_deck = Catalog.ids().duplicate()
				_shuffle(general_deck)
				general_deck = general_deck.slice(0, 6)
		players.append({"id": i, "name": names[i], "stack": STARTING_STACK,
			"hole": [], "deck": general_deck, "draw_pile": [], "generals": [], "general_streets": [],
			"folded": false, "all_in": false, "street_bet": 0, "total_bet": 0,
			"bans": [], "result": {}})
	phase = "showdown"
	next_hand()

func next_hand() -> void:
	if players.is_empty() or phase != "showdown":
		return
	var alive: Array = []
	for p in players:
		if p.stack > 0:
			alive.append(p.id)
	if players[0].stack <= 0 or alive.size() <= 1:
		phase = "match_over"
		actor = -1
		final_message = "一统天下！你赢得了全部筹码。" if players[0].stack > 0 else "本场战局结束，你的筹码已耗尽。"
		_log(final_message)
		changed.emit()
		return
	hand_number += 1
	hand_draw_settings = draw_settings.duplicate()
	dealer = _next_in(dealer, alive)
	board.clear()
	_discard.clear()
	_deck = range(52)
	_shuffle(_deck)
	pot = 0
	street = 0
	current_bet = BIG_BLIND
	min_raise = BIG_BLIND
	payouts.clear()
	final_message = ""
	showdown_revealed = false
	last_error = ""
	resolution_queue.clear()
	resolution_index = 0
	_skill_plans.clear()
	rank_overrides.clear()
	_draft_offers.clear()
	_draft_selected.clear()
	_draft_usage.clear()
	_private_notes.clear()
	_reserved_board.clear()
	_mimic_targets.clear()
	_acted_at = [-1, -1, -1, -1]
	for p in players:
		p.hole = []
		p.generals = []
		p.general_streets = []
		p.bans = []
		p.result = {}
		p.street_bet = 0
		p.total_bet = 0
		p.folded = p.stack <= 0
		p.all_in = false
		if mode == MODE_DRAFT:
			p.deck = []
			p.draw_pile = []
			_draft_usage[p.id] = 0
			_private_notes[p.id] = []
		elif mode == MODE_FIXED:
			p.draw_pile = []
			if not p.folded:
				p.generals = p.deck.duplicate()
				for _skill in p.generals:
					p.general_streets.append(0)
		else:
			p.draw_pile = p.deck.duplicate()
			_shuffle(p.draw_pile)
	sb = dealer if alive.size() == 2 else _next_in(dealer, alive)
	bb = _next_in(sb, alive)
	_log("—— 第 %d 手 · %s 坐庄 ——" % [hand_number, players[dealer].name])
	if mode == MODE_FIXED:
		for id in _clockwise(dealer, alive):
			for skill in players[id].generals:
				_log("固定技能 · %s：%s（%s）。" % [players[id].name, Catalog.display_effect(skill),
					"主动，河牌下注结束后统一提交" if skill in ACTIVE_SKILLS else "被动立即生效"])
	_pay(sb, SMALL_BLIND)
	_pay(bb, BIG_BLIND)
	_log("%s 下小盲 %d；%s 下大盲 %d。" % [players[sb].name, players[sb].street_bet, players[bb].name, players[bb].street_bet])
	var deal_order := _clockwise(dealer, alive)
	for _round in range(2):
		for id in deal_order:
			players[id].hole.append(_draw_card())
	if mode == MODE_DRAFT:
		_begin_skill_selection()
	else:
		phase = "betting"
		_pending = _actionable()
		actor = bb
		_advance_actor()
	changed.emit()

func legal_actions() -> Dictionary:
	var unavailable := {"can_check": false, "call_amount": 0, "to_call": 0,
		"can_raise": false, "min_raise_to": 0, "max_raise_to": 0, "can_all_in": false}
	if phase != "betting" or actor < 0 or actor >= players.size():
		return unavailable
	var p: Dictionary = players[actor]
	var owed: int = maxi(0, current_bet - p.street_bet)
	var maximum: int = p.street_bet + p.stack
	var minimum: int = BIG_BLIND if current_bet < BIG_BLIND else current_bet + min_raise
	var raise_right := _can_reopen(actor) and _actionable().size() > 1
	return {"can_check": owed == 0, "call_amount": mini(owed, p.stack), "to_call": owed,
		"can_raise": raise_right and maximum >= minimum and maximum > current_bet,
		"min_raise_to": minimum, "max_raise_to": maximum,
		"can_all_in": p.stack > 0 and (maximum <= current_bet or raise_right)}

func act(kind: String, amount: int = 0) -> bool:
	last_error = ""
	if phase != "betting" or actor < 0 or actor not in _actionable():
		return _fail("当前不是可行动的下注回合。")
	var id := actor
	var p: Dictionary = players[id]
	var legal := legal_actions()
	var raised := false
	match kind:
		"fold":
			p.folded = true
			_log("%s 弃牌。" % p.name)
		"check":
			if not legal.can_check:
				return _fail("当前需要跟注，不能过牌。")
			_log("%s 过牌。" % p.name)
		"call":
			if legal.to_call <= 0:
				return _fail("当前无需跟注，请选择过牌。")
			_pay(id, legal.call_amount)
			_log("%s 跟注 %d%s。" % [p.name, legal.call_amount, "（全下）" if p.all_in else ""])
		"raise":
			if not legal.can_raise or amount < legal.min_raise_to or amount > legal.max_raise_to:
				return _fail("加注金额或加注权限不合法；金额表示本轮加注至。")
			_raise_to(id, amount)
			raised = true
		"all_in":
			if not legal.can_all_in:
				return _fail("短额全下未重新开放你的加注权限。")
			if legal.max_raise_to > current_bet:
				_raise_to(id, legal.max_raise_to)
				raised = true
			else:
				var chips: int = p.stack
				_pay(id, chips)
				_log("%s 全下 %d。" % [p.name, chips])
		_:
			return _fail("未知的下注行动。")
	if mode == MODE_DRAFT:
		if kind == "check" and "check_redraw" in p.generals:
			if not _deck.is_empty():
				_replace_hole(id, _rng.randi_range(0, p.hole.size() - 1))
				_log("%s 的过牌换牌触发：随机替换一张底牌（牌面保密）。" % p.name)
			else:
				_log("%s 的过牌换牌未触发：剩余牌堆已空。" % p.name)
		if kind == "all_in" and street == 1 and "flop_all_in_draw" in p.generals and p.hole.size() == 2:
			if not _deck.is_empty():
				p.hole.append(_draw_card())
				_log("%s 翻牌主动全下，额外获得一张底牌（牌面保密）。" % p.name)
	_acted_at[id] = current_bet
	_pending.erase(id)
	if raised:
		for other in _actionable():
			if other != id and players[other].street_bet < current_bet and other not in _pending:
				_pending.append(other)
	if _contenders().size() == 1:
		_award_uncontested()
	else:
		_advance_actor()
	changed.emit()
	return true

func play_ai_turn() -> bool:
	if phase != "betting" or actor < 0:
		return false
	# The policy has no access to opponents' hole cards or undisclosed skill plans.
	var decision := _ai_bet(view_for(actor))
	return act(decision.kind, decision.get("amount", 0))

func submit_skill_plan(player_id: int, plan: Array) -> bool:
	last_error = ""
	if phase != "skill_commit" or player_id not in _contenders():
		return _fail("当前无法提交技能。")
	if _skill_plans.has(player_id):
		return _fail("技能方案已锁定，不能修改。")
	if mode == MODE_DRAFT and plan.size() > 1:
		return _fail("每个下注前窗口最多发动一次技能。")
	var normalized: Array = []
	var used: Array = []
	for entry in plan:
		if not entry is Dictionary:
			return _fail("技能方案格式不正确。")
		if mode == MODE_DRAFT:
			var draft_reason := validate_skill_intent(player_id, entry)
			if not draft_reason.is_empty():
				return _fail(draft_reason)
			normalized.append(_normalize_draft_intent(entry))
			continue
		var skill: String = entry.get("skill", "")
		var target: int = entry.get("target", -1)
		var slot: int = entry.get("slot", -1)
		if skill not in players[player_id].generals or skill not in ACTIVE_SKILLS or skill in used:
			return _fail("只能选择已亮出的主动技能，且每张每手仅使用一次。")
		var reason := _skill_invalid_reason(player_id, skill, target, slot)
		if not reason.is_empty():
			return _fail(reason)
		used.append(skill)
		normalized.append({"skill": skill, "target": target, "slot": slot})
	_skill_plans[player_id] = normalized
	_try_finish_commits()
	changed.emit()
	return true

func resolve_next_skill() -> bool:
	if phase != "skill_resolve":
		return false
	if resolution_index >= resolution_queue.size():
		_finish_skill_window()
		changed.emit()
		return true
	var entry: Dictionary = resolution_queue[resolution_index]
	resolution_index += 1
	if mode == MODE_DRAFT:
		_resolve_draft_skill(entry)
		if resolution_index >= resolution_queue.size():
			_finish_skill_window()
		changed.emit()
		return true
	var id: int = entry.player_id
	var skill: String = entry.skill
	var reason := _skill_invalid_reason(id, skill, entry.target, entry.slot)
	var general: String = Catalog.display_effect(skill)
	if not reason.is_empty():
		_log("%s · %s：%s，技能已耗用。" % [players[id].name, general, reason])
	else:
		match skill:
			"replace_board":
				var index := _highest_board_index()
				var old: int = board[index]
				_discard.append(old)
				board[index] = _draw_card()
				_log("%s · %s：公共牌 %s 替换为 %s。" % [players[id].name, general, _card_text(old), _card_text(board[index])])
			"remove_board":
				var index := _highest_board_index()
				var old: int = board[index]
				_discard.append(old)
				board.remove_at(index)
				_log("%s · %s：移除公共牌 %s，剩余 %d 张。" % [players[id].name, general, _card_text(old), board.size()])
			"replace_self":
				_replace_hole(id, entry.slot)
				_log("%s · %s：替换自己的第 %d 张底牌（牌面保密）。" % [players[id].name, general, entry.slot + 1])
			"replace_enemy":
				_replace_hole(entry.target, _rng.randi_range(0, 1))
				_log("%s · %s：随机替换 %s 的一张底牌（牌面保密）。" % [players[id].name, general, players[entry.target].name])
			"ban_straight":
				players[entry.target].bans.append("straight")
				_log("%s · %s：%s 本手不能使用顺子或同花顺。" % [players[id].name, general, players[entry.target].name])
			"ban_flush":
				players[entry.target].bans.append("flush")
				_log("%s · %s：%s 本手不能使用同花或同花顺。" % [players[id].name, general, players[entry.target].name])
	if resolution_index >= resolution_queue.size():
		_settle_showdown()
	changed.emit()
	return true

func view_for(player_id: int) -> Dictionary:
	var visible: Array = []
	for p in players:
		var cards_visible: bool = p.id == player_id or (showdown_revealed and not p.folded)
		var public_player: Dictionary = {
			"id": p.id, "name": p.name, "stack": p.stack,
			"hole": p.hole.duplicate() if cards_visible else [],
			"generals": p.generals.duplicate(), "general_streets": p.general_streets.duplicate(),
			"folded": p.folded, "all_in": p.all_in,
			"street_bet": p.street_bet, "total_bet": p.total_bet,
			"bans": _effective_bans(p.id), "result": p.result.duplicate(true),
			"rank_overrides": _visible_overrides(p.hole) if cards_visible else {}}
		if p.id == player_id:
			public_player["deck"] = p.deck.duplicate()
		visible.append(public_player)
	return {"player_id": player_id, "mode": mode, "players": visible, "board": board.duplicate(),
		"dealer": dealer, "sb": sb, "bb": bb, "actor": actor, "pot": pot,
		"current_bet": current_bet, "min_raise": min_raise, "street": street,
		"hand_number": hand_number, "phase": phase,
		"draw_settings": draw_settings.duplicate(), "hand_draw_settings": hand_draw_settings.duplicate(),
		"skill_choices": skill_choices_for(player_id), "private_notes": private_notes_for(player_id),
		"skill_usage": skill_usage_for(player_id),
		"legal": legal_actions().duplicate(true) if actor == player_id else {},
		"resolution_queue": resolution_queue.duplicate(true) if phase in ["skill_resolve", "showdown", "match_over"] else [],
		"resolution_index": resolution_index, "payouts": payouts.duplicate(true)}

func debug_validate() -> Array[String]:
	var errors: Array[String] = []
	var chips := pot
	var cards: Array = board.duplicate()
	cards.append_array(_deck)
	cards.append_array(_discard)
	for reserved: Array in _reserved_board.values():
		cards.append_array(reserved)
	for p in players:
		chips += int(p.stack)
		cards.append_array(p.hole)
		if p.stack < 0 or p.total_bet < 0 or p.street_bet < 0:
			errors.append("negative chips")
		var maximum_generals: int = FIXED_SKILL_COUNT if mode in [MODE_FIXED, MODE_DRAFT] else 3
		if p.generals.size() > maximum_generals or _unique(p.generals).size() != p.generals.size():
			errors.append("invalid general draw")
		if mode == MODE_FIXED:
			if p.deck.size() != FIXED_SKILL_COUNT or not p.draw_pile.is_empty():
				errors.append("invalid fixed skill deck")
			var expected_streets: Array = [0] if p.hole.size() == 2 else []
			if p.general_streets != expected_streets or (p.hole.size() == 2 and p.generals != p.deck):
				errors.append("fixed skills changed during hand")
		if mode == MODE_DRAFT:
			if not p.draw_pile.is_empty() or p.hole.size() > 3:
				errors.append("invalid draft hand")
			if phase != "skill_selection" and p.hole.size() >= 2 and (p.generals.size() != 1 or p.generals != p.deck or p.general_streets != [0]):
				errors.append("invalid chosen draft skill")
			if int(_draft_usage.get(p.id, 0)) > (2 if "shift_rank" in p.generals else 1):
				errors.append("draft skill usage exceeded")
	if chips != STARTING_STACK * 4:
		errors.append("chip conservation: %d" % chips)
	if hand_number > 0 and cards.size() != 52:
		errors.append("physical card count: %d" % cards.size())
	if _unique(cards).size() != cards.size():
		errors.append("duplicate physical card")
	if phase == "betting" and actor not in _actionable():
		errors.append("invalid actor")
	return errors

func _can_reopen(id: int) -> bool:
	# Cumulative short raises reopen betting only once they amount to a full raise.
	return _acted_at[id] < 0 or current_bet - _acted_at[id] >= min_raise or (_acted_at[id] == 0 and current_bet < BIG_BLIND)

func _raise_to(id: int, total: int) -> void:
	var increment := total - current_bet
	var full_raise := total >= BIG_BLIND if current_bet < BIG_BLIND else increment >= min_raise
	_pay(id, total - int(players[id].street_bet))
	if full_raise:
		min_raise = maxi(BIG_BLIND, increment)
		for other in _actionable():
			_acted_at[other] = -1
	current_bet = total
	_log("%s %s至 %d%s。" % [players[id].name, "加注" if full_raise else "短额全下", total,
		"（全下）" if players[id].all_in and full_raise else ""])

func _pay(id: int, amount: int) -> void:
	var paid: int = mini(maxi(amount, 0), players[id].stack)
	players[id].stack -= paid
	players[id].street_bet += paid
	players[id].total_bet += paid
	pot += paid
	players[id].all_in = players[id].stack == 0

func _advance_actor() -> void:
	var available := _actionable()
	for id in _pending.duplicate():
		if id not in available:
			_pending.erase(id)
	# There is no new betting into a dry side pot, but a remaining player may still owe a call.
	if available.size() == 1:
		# A short big blind is not a full wager when nobody can contest a side pot.
		# In heads-up play the small blind may already cover the short big blind.
		var actual_wager := 0
		for id in _contenders():
			actual_wager = maxi(actual_wager, players[id].street_bet)
		current_bet = mini(current_bet, actual_wager)
		if players[available[0]].street_bet >= current_bet:
			_pending.clear()
	if _pending.is_empty():
		_end_betting_round()
		return
	actor = _next_in(actor, _pending)

func _end_betting_round() -> void:
	_refund_uncalled()
	actor = -1
	if street == 3:
		if mode == MODE_DRAFT:
			_settle_showdown()
		else:
			_begin_skill_commit()
		return
	street += 1
	current_bet = 0
	min_raise = BIG_BLIND
	_acted_at = [-1, -1, -1, -1]
	for p in players:
		p.street_bet = 0
	var count := 3 if street == 1 else 1
	for _i in range(count):
		board.append(_draw_board_card(street))
	_log("%s：%s。" % [["", "翻牌", "转牌", "河牌"][street], _board_text()])
	var draw_key: String = ["", "flop", "turn", "river"][street]
	if mode in [MODE_FIXED, MODE_DRAFT]:
		pass # Fixed skills are already public and active from the start of the hand.
	elif hand_draw_settings[draw_key]:
		for id in _clockwise(dealer, _contenders()):
			var skill: String = players[id].draw_pile.pop_back()
			players[id].generals.append(skill)
			players[id].general_streets.append(street)
			_log("%s 亮出 %s（%s）。" % [players[id].name, Catalog.display_effect(skill), "主动" if skill in ACTIVE_SKILLS else "被动立即生效"])
	else:
		_log("%s：本阶段不抽取技能牌。" % ["", "翻牌", "转牌", "河牌"][street])
	if mode == MODE_DRAFT:
		_begin_skill_commit()
	else:
		_pending = _actionable()
		actor = dealer
		_advance_actor()

func _refund_uncalled() -> void:
	var largest := 0
	var second := 0
	var leader := -1
	for p in players:
		var amount: int = p.total_bet
		if amount > largest:
			second = largest
			largest = amount
			leader = p.id
		else:
			second = maxi(second, amount)
	if leader < 0 or largest <= second:
		return
	var refund := largest - second
	players[leader].stack += refund
	players[leader].total_bet -= refund
	players[leader].street_bet = maxi(0, players[leader].street_bet - refund)
	players[leader].all_in = players[leader].stack == 0
	pot -= refund
	_log("退回 %s 未被跟注的 %d 筹码。" % [players[leader].name, refund])

func _begin_skill_commit() -> void:
	phase = "skill_commit"
	actor = -1
	_skill_plans.clear()
	resolution_queue.clear()
	resolution_index = 0
	_log("%s下注前：各方同时决定发动或跳过技能。" % ["翻前", "翻牌", "转牌", "河牌"][street] if mode == MODE_DRAFT else "下注结束。各方同时暗选主动技能；提交后统一揭示。")
	# Every policy receives a snapshot before any policy's selection is committed.
	var snapshots: Dictionary = {}
	for id in _contenders():
		snapshots[id] = view_for(id)
	for p in players:
		if p.folded or p.hole.is_empty():
			_skill_plans[p.id] = []
		elif p.id != 0 and _auto_ai_skills:
			_skill_plans[p.id] = _ai_skill_plan(snapshots[p.id])
	_try_finish_commits()

func _try_finish_commits() -> void:
	for id in _contenders():
		if not _skill_plans.has(id):
			return
	phase = "skill_resolve"
	resolution_queue.clear()
	for id in _clockwise(dealer, _contenders()):
		for action in _skill_plans[id]:
			var entry: Dictionary = action.duplicate(true)
			entry["player_id"] = id
			resolution_queue.append(entry)
			if mode == MODE_DRAFT:
				_draft_usage[id] = int(_draft_usage.get(id, 0)) + 1
	_log("技能方案全部锁定，共 %d 项；从庄家左侧开始顺时针结算。" % resolution_queue.size())

func _skill_invalid_reason(id: int, skill: String, target: int, slot: int) -> String:
	if id not in _contenders():
		return "施放者已弃牌"
	if skill == "remove_board" and board.size() <= 3:
		return "公共牌至少保留三张"
	if skill in ["replace_board", "remove_board"] and board.is_empty():
		return "没有可操作的公共牌"
	if skill in ["replace_board", "replace_self", "replace_enemy"] and _deck.is_empty():
		return "剩余牌堆已空"
	if skill == "replace_self" and (slot < 0 or slot >= players[id].hole.size()):
		return "请选择自己的第一张或第二张底牌"
	if skill in ["replace_enemy", "ban_straight", "ban_flush"]:
		if target == id or target not in _contenders():
			return "目标必须是其他尚未弃牌的玩家"
		var ban := "straight" if skill == "ban_straight" else "flush"
		if skill != "replace_enemy" and ban in players[target].bans:
			return "目标已受到同类封禁"
	return ""

func _replace_hole(id: int, slot: int) -> void:
	var old_card: int = players[id].hole[slot]
	_discard.append(old_card)
	rank_overrides.erase(old_card)
	players[id].hole[slot] = _draw_card()

func _highest_board_index() -> int:
	var best := 0
	for i in range(1, board.size()):
		if board[i] % 13 > board[best] % 13:
			best = i
	return best

func _settle_showdown() -> void:
	phase = "showdown"
	actor = -1
	showdown_revealed = true
	_refund_uncalled()
	for id in _contenders():
		var p: Dictionary = players[id]
		p.result = _evaluate_player(id, true)
		_log("%s 摊牌：%s。" % [p.name, p.result.get("name", "未知牌型")])
	payouts.clear()
	var levels: Array = []
	for p in players:
		if p.total_bet > 0 and p.total_bet not in levels:
			levels.append(p.total_bet)
	levels.sort()
	var previous := 0
	var total_paid := 0
	for level in levels:
		var contributors: Array = []
		var eligible: Array = []
		for p in players:
			if p.total_bet >= level:
				contributors.append(p.id)
				if not p.folded:
					eligible.append(p.id)
		var amount: int = (int(level) - previous) * contributors.size()
		previous = level
		if amount <= 0:
			continue
		assert(not eligible.is_empty(), "Side pot has no eligible player")
		var winners: Array = [eligible[0]]
		for id in eligible.slice(1):
			var comparison: int = Evaluator.compare(players[id].result, players[winners[0]].result)
			if comparison > 0:
				winners = [id]
			elif comparison == 0:
				winners.append(id)
		var shares: Dictionary = {}
		var share: int = amount / winners.size()
		var remainder: int = amount % winners.size()
		var odd_order := _clockwise(dealer, winners)
		for i in range(odd_order.size()):
			var id: int = odd_order[i]
			var awarded := share + (1 if i < remainder else 0)
			players[id].stack += awarded
			shares[id] = awarded
		payouts.append({"amount": amount, "winners": winners, "eligible": eligible, "shares": shares,
			"label": "主池" if payouts.is_empty() else "边池 %d" % payouts.size()})
		var winner_names: Array[String] = []
		for id in odd_order:
			winner_names.append("%s +%d" % [players[id].name, shares[id]])
		_log("%s %d：%s。" % [payouts.back().label, amount, "、".join(winner_names)])
		total_paid += amount
	assert(total_paid == pot, "Payout must equal pot")
	pot = 0
	var summary: Array[String] = []
	for p in players:
		var won := 0
		for payout in payouts:
			won += int(payout.shares.get(p.id, 0))
		if won > 0:
			summary.append("%s 获得 %d" % [p.name, won])
	final_message = "；".join(summary) + "。"

func _award_uncontested() -> void:
	_refund_uncalled()
	var id: int = _contenders()[0]
	var amount := pot
	players[id].stack += amount
	payouts = [{"amount": amount, "winners": [id], "eligible": [id], "shares": {id: amount}, "label": "底池"}]
	pot = 0
	phase = "showdown"
	actor = -1
	showdown_revealed = false
	final_message = "%s 获得底池 %d，其他玩家全部弃牌。" % [players[id].name, amount]
	_log(final_message)

func _ai_bet(view: Dictionary) -> Dictionary:
	var id: int = view.player_id
	var p: Dictionary = view.players[id]
	var legal: Dictionary = view.legal
	var strength := _visible_strength(p, view.board)
	var call_cost: int = legal.call_amount
	var pot_odds := float(call_cost) / maxf(1.0, view.pot + call_cost)
	if not legal.can_check and strength + _rng.randf_range(-0.12, 0.18) < pot_odds + 0.12:
		return {"kind": "fold"}
	if legal.can_raise and _rng.randf() < 0.12 + strength * 0.28:
		var target: int = view.current_bet + maxi(view.min_raise, int(view.pot * (0.35 + strength * 0.35)))
		target = clampi(target, legal.min_raise_to, legal.max_raise_to)
		return {"kind": "raise", "amount": target}
	if legal.can_all_in and not legal.can_raise and legal.max_raise_to > view.current_bet and strength > 0.6 and _rng.randf() < 0.5:
		return {"kind": "all_in"}
	return {"kind": "check" if legal.can_check else "call"}

func _visible_strength(p: Dictionary, community: Array) -> float:
	if community.size() >= 3:
		var evaluated: Dictionary = Evaluator.evaluate(p.hole, community, _passives(p.generals), p.bans, p.get("rank_overrides", {}))
		return clampf(0.18 + int(evaluated.category) * 0.115, 0.12, 0.98)
	var ranks: Dictionary = p.get("rank_overrides", {})
	var rank_a: int = ranks.get(p.hole[0], p.hole[0] % 13 + 2)
	var rank_b: int = ranks.get(p.hole[1], p.hole[1] % 13 + 2)
	var value := float(rank_a + rank_b) / 42.0
	if rank_a == rank_b:
		value += 0.25
	if int(p.hole[0] / 13) == int(p.hole[1] / 13):
		value += 0.07
	if absi(rank_a - rank_b) == 1:
		value += 0.04
	return clampf(value, 0.15, 0.95)

func _ai_skill_plan(view: Dictionary) -> Array:
	if mode == MODE_DRAFT:
		return _draft_ai_skill_plan(view)
	var p: Dictionary = view.players[view.player_id]
	var targets: Array = []
	for other in view.players:
		if other.id != p.id and not other.folded:
			targets.append(other.id)
	var plan: Array = []
	var strength := _visible_strength(p, view.board)
	for skill in p.generals:
		if skill not in ACTIVE_SKILLS:
			continue
		var target := -1
		var slot := -1
		match skill:
			"remove_board":
				if view.board.size() <= 3 or strength > 0.62 or _rng.randf() < 0.35:
					continue
			"replace_board":
				if strength > 0.62 or _rng.randf() < 0.25:
					continue
			"replace_self":
				if strength > 0.62 or _rng.randf() < 0.25:
					continue
				slot = 0 if p.hole[0] % 13 <= p.hole[1] % 13 else 1
				if "two_wild_rank" in p.generals and p.hole[slot] % 13 == 0:
					slot = 1 - slot
					if p.hole[slot] % 13 == 0:
						continue
			"replace_enemy", "ban_straight", "ban_flush":
				var valid: Array = []
				for other_id in targets:
					var ban := "straight" if skill == "ban_straight" else "flush"
					if skill == "replace_enemy" or ban not in view.players[other_id].bans:
						valid.append(other_id)
				if valid.is_empty():
					continue
				target = valid[_rng.randi_range(0, valid.size() - 1)]
		plan.append({"skill": skill, "target": target, "slot": slot})
	return plan

func _contenders() -> Array:
	var result: Array = []
	for p in players:
		if not p.folded and p.hole.size() >= 2:
			result.append(p.id)
	return result

func _actionable() -> Array:
	var result: Array = []
	for p in players:
		if not p.folded and not p.all_in and p.stack > 0:
			result.append(p.id)
	return result

func _next_in(after: int, seats: Array) -> int:
	if seats.is_empty():
		return -1
	for step in range(1, players.size() + 1):
		var id := (after + step) % players.size()
		if id in seats:
			return id
	return -1

func _clockwise(after: int, seats: Array) -> Array:
	var ordered: Array = []
	for step in range(1, players.size() + 1):
		var id := (after + step) % players.size()
		if id in seats:
			ordered.append(id)
	return ordered

func _passives(generals: Array) -> Array:
	var result: Array = []
	for skill in generals:
		if skill not in (DRAFT_ACTIVE_SKILLS if mode == MODE_DRAFT else ACTIVE_SKILLS):
			result.append(skill)
	return result

func skill_choices_for(player_id: int) -> Array:
	if mode != MODE_DRAFT or phase != "skill_selection":
		return []
	return _draft_offers.get(player_id, []).duplicate()

func choose_skill(player_id: int, skill: String) -> bool:
	last_error = ""
	if mode != MODE_DRAFT or phase != "skill_selection" or player_id not in _contenders():
		return _fail("当前无法选择技能。")
	if _draft_selected.has(player_id):
		return _fail("本手技能已经选定。")
	if skill not in _draft_offers.get(player_id, []):
		return _fail("请选择本手提供的三个技能之一。")
	_draft_selected[player_id] = skill
	_finish_skill_selection()
	changed.emit()
	return true

func private_notes_for(player_id: int) -> Array:
	return _private_notes.get(player_id, []).duplicate()

func skill_usage_for(player_id: int) -> Dictionary:
	var info := {"limit": 0, "used": 0, "remaining": 0, "can_use": false, "reason": "当前没有可用技能。"}
	if player_id < 0 or player_id >= players.size() or players[player_id].generals.is_empty():
		return info
	var skill: String = players[player_id].generals[0]
	var active: bool = skill in (DRAFT_ACTIVE_SKILLS if mode == MODE_DRAFT else ACTIVE_SKILLS)
	info.limit = (2 if skill == "shift_rank" and mode == MODE_DRAFT else 1) if active else 0
	info.used = int(_draft_usage.get(player_id, 0)) if mode == MODE_DRAFT else 0
	info.remaining = maxi(0, info.limit - info.used)
	if phase != "skill_commit":
		info.reason = "当前不是技能发动窗口。"
	elif player_id not in _contenders():
		info.reason = "弃牌或离桌玩家不能发动技能。"
	elif not active:
		info.reason = "被动技能自动生效。"
	elif _skill_plans.has(player_id):
		info.reason = "本轮方案已锁定。"
	elif info.remaining <= 0:
		info.reason = "本手发动次数已用尽。"
	else:
		info.can_use = true
		info.reason = ""
	return info

func validate_skill_intent(player_id: int, entry: Dictionary) -> String:
	if phase != "skill_commit" or player_id not in _contenders():
		return "当前无法提交技能。"
	if _skill_plans.has(player_id):
		return "本轮技能方案已锁定。"
	if not entry.get("skill", "") is String:
		return "技能格式不正确。"
	var skill: String = entry.get("skill", "")
	if skill not in players[player_id].generals:
		return "只能发动本手已公开的技能。"
	if mode == MODE_DRAFT:
		var usage := skill_usage_for(player_id)
		if not usage.can_use:
			return usage.reason
		return _draft_intent_reason(player_id, entry)
	if skill not in ACTIVE_SKILLS:
		return "被动技能自动生效。"
	return _skill_invalid_reason(player_id, skill, entry.get("target", -1), entry.get("slot", -1))

func current_hand_for(player_id: int) -> Dictionary:
	if player_id < 0 or player_id >= players.size():
		return Evaluator.evaluate([], [])
	if showdown_revealed and not players[player_id].result.is_empty():
		return players[player_id].result.duplicate(true)
	return _evaluate_player(player_id, false)

func _evaluate_player(player_id: int, final: bool) -> Dictionary:
	var p: Dictionary = players[player_id]
	var evaluated_hole: Array = p.hole
	var copied := -1
	if final and mode == MODE_DRAFT and _mimic_targets.has(player_id):
		copied = _mimic_targets[player_id]
		# Copy physical cards directly, never the target's own mimic result.
		evaluated_hole = players[copied].hole
	var result: Dictionary = Evaluator.evaluate(evaluated_hole, board, _passives(p.generals), _effective_bans(player_id), rank_overrides)
	if mode == MODE_DRAFT and _mimic_targets.has(player_id):
		var explanations: Array = result.get("explanation", []).duplicate()
		if final:
			explanations.append("按 %s 的最终实体底牌及变点数计算（不递归复制技能）。" % players[copied].name)
			result["copied_from"] = copied
		else:
			explanations.append("已锁定摊牌时复制 %s 的最终底牌；当前预览仍使用自己的底牌。" % players[_mimic_targets[player_id]].name)
		result["explanation"] = explanations
	return result

func _effective_bans(player_id: int) -> Array:
	var bans: Array = players[player_id].bans.duplicate()
	if mode == MODE_DRAFT:
		for other in players:
			if other.id != player_id and not other.folded and other.hole.size() >= 2 and "ban_five" in other.generals:
				if "ban_five" not in bans:
					bans.append("ban_five")
	return bans

func _visible_overrides(cards: Array) -> Dictionary:
	var visible: Dictionary = {}
	for card in cards:
		if rank_overrides.has(card):
			visible[card] = rank_overrides[card]
	return visible

func _begin_skill_selection() -> void:
	phase = "skill_selection"
	actor = -1
	_log("底牌已发出。每人从随机三个技能中选择一个，全部选定后统一公开。")
	for id in _contenders():
		var offers: Array = Catalog.ids(MODE_DRAFT)
		_shuffle(offers)
		_draft_offers[id] = offers.slice(0, 3)
	for id in _contenders():
		if id != 0 and _auto_ai_skills:
			_draft_selected[id] = _ai_choose_draft_skill(view_for(id), _draft_offers[id])
	_finish_skill_selection()

func _finish_skill_selection() -> void:
	for id in _contenders():
		if not _draft_selected.has(id):
			return
	for id in _clockwise(dealer, _contenders()):
		var skill: String = _draft_selected[id]
		players[id].deck = [skill]
		players[id].generals = [skill]
		players[id].general_streets = [0]
		_log("%s 选择 %s（%s）。" % [players[id].name, Catalog.display_effect(skill, MODE_DRAFT), "主动" if skill in DRAFT_ACTIVE_SKILLS else "被动立即生效"])
	_begin_skill_commit()

func _finish_skill_window() -> void:
	if mode != MODE_DRAFT:
		_settle_showdown()
		return
	phase = "betting"
	_pending = _actionable()
	actor = bb if street == 0 else dealer
	_advance_actor()

func _normalize_draft_intent(entry: Dictionary) -> Dictionary:
	return {"skill": entry.get("skill", ""), "target": entry.get("target", -1),
		"slot": entry.get("slot", -1), "targets": entry.get("targets", []).duplicate(),
		"board_slot": entry.get("board_slot", -1), "suit": entry.get("suit", -1)}

func _draft_intent_reason(player_id: int, entry: Dictionary) -> String:
	if player_id not in _contenders():
		return "施放者已弃牌或离桌。"
	var skill: String = entry.get("skill", "")
	if skill not in DRAFT_ACTIVE_SKILLS or skill not in players[player_id].generals:
		return "本手没有该主动技能。"
	for field in ["target", "slot", "board_slot", "suit"]:
		if not entry.get(field, -1) is int:
			return "技能目标格式不正确。"
	if not entry.get("targets", []) is Array:
		return "技能目标列表格式不正确。"
	var target: int = entry.get("target", -1)
	var slot: int = entry.get("slot", -1)
	if skill in ["mimic_hole", "replace_enemy"] and (target == player_id or target not in _contenders()):
		return "请选择其他尚未弃牌的玩家，全下玩家也可被选择。"
	if skill in ["replace_self", "shift_rank"] and (slot < 0 or slot >= players[player_id].hole.size()):
		return "请选择自己的一张底牌。"
	if skill == "peek_two":
		var targets: Array = entry.get("targets", [])
		if _contenders().size() < 3:
			return "场上不足两名可查看的对手。"
		if targets.size() != 2 or targets[0] == targets[1]:
			return "请选择两名不同的对手。"
		for other in targets:
			if not other is int or other == player_id or other not in _contenders():
				return "查看目标必须是其他尚未弃牌的玩家。"
	if skill == "suit_count" and (entry.get("suit", -1) < 0 or entry.get("suit", -1) > 3):
		return "请选择一种花色。"
	if skill == "choose_board_replace" and (entry.get("board_slot", -1) < 0 or entry.get("board_slot", -1) >= board.size()):
		return "请选择一张已发出的公共牌。"
	if skill in ["replace_self", "replace_enemy", "choose_board_replace"] and _deck.is_empty():
		return "剩余牌堆已空。"
	if skill == "forecast_board":
		if street >= 3:
			return "河牌阶段已没有下一街公共牌。"
		var needed := 3 if street == 0 else 1
		if not _reserved_board.has(street + 1) and _deck.size() < needed:
			return "剩余牌不足以预留下一街公共牌。"
	return ""

func _resolve_draft_skill(entry: Dictionary) -> void:
	var id: int = entry.player_id
	var skill: String = entry.skill
	var effect: String = Catalog.display_effect(skill, MODE_DRAFT)
	var prefix := "%s · %s：" % [players[id].name, effect]
	var reason := _draft_intent_reason(id, entry)
	if not reason.is_empty():
		_log(prefix + reason + "本次发动已耗用。")
		return
	match skill:
		"mimic_hole":
			_mimic_targets[id] = entry.target
			_log(prefix + "将在摊牌时按 %s 的最终底牌计算；当前牌面保密。" % players[entry.target].name)
		"forecast_board":
			var next_street := street + 1
			if not _reserved_board.has(next_street):
				var reserved: Array = []
				for _i in range(3 if street == 0 else 1):
					reserved.append(_draw_card())
				_reserved_board[next_street] = reserved
			var preview: Array[String] = []
			for card in _reserved_board[next_street]:
				preview.append(_card_text(card))
			_add_private_note(id, "预知%s将发出的公共牌：%s。" % [["翻前", "翻牌", "转牌", "河牌"][next_street], " ".join(preview)])
			_log(prefix + "已私下查看下一街公共牌。")
		"suit_count":
			var counts: Array[String] = []
			for other in _contenders():
				var count := 0
				for card in players[other].hole:
					if int(card / 13) == entry.suit:
						count += 1
				counts.append("%s %d 张" % [players[other].name, count])
			_add_private_note(id, "花色统计 %s：%s（当时记录，换牌后可能变化）。" % [["♠", "♥", "♣", "♦"][entry.suit], "；".join(counts)])
			_log(prefix + "已私下查看所选花色的底牌数量。")
		"choose_board_replace":
			var old: int = board[entry.board_slot]
			_discard.append(old)
			board[entry.board_slot] = _draw_card()
			_log(prefix + "公共牌第 %d 张 %s 替换为 %s。" % [entry.board_slot + 1, _card_text(old), _card_text(board[entry.board_slot])])
		"peek_two":
			var notes: Array[String] = []
			for other in entry.targets:
				var card: int = players[other].hole[_rng.randi_range(0, players[other].hole.size() - 1)]
				notes.append("%s 的一张底牌为 %s" % [players[other].name, _effective_card_text(card)])
			_add_private_note(id, "窥牌：%s（当时记录，之后换牌或变点数不会更新此记录）。" % "；".join(notes))
			_log(prefix + "已私下查看两名指定对手各一张底牌。")
		"replace_self":
			_replace_hole(id, entry.slot)
			_log(prefix + "替换自己第 %d 张底牌（牌面保密）。" % (entry.slot + 1))
		"replace_enemy":
			_replace_hole(entry.target, _rng.randi_range(0, players[entry.target].hole.size() - 1))
			_log(prefix + "随机替换 %s 的一张底牌（牌面保密）。" % players[entry.target].name)
		"shift_rank":
			var card: int = players[id].hole[entry.slot]
			var before: int = rank_overrides.get(card, card % 13 + 2)
			var delta: int = -1 if _rng.randi_range(0, 1) == 0 else 1
			rank_overrides[card] = wrapi(before - 2 + delta, 0, 13) + 2
			_add_private_note(id, "第 %d 张底牌点数 %d → %d（当时记录；实体牌未更换）。" % [entry.slot + 1, before, rank_overrides[card]])
			_log(prefix + "随机调整选定底牌的点数（牌面保密）。")

func _add_private_note(player_id: int, message: String) -> void:
	if not _private_notes.has(player_id):
		_private_notes[player_id] = []
	_private_notes[player_id].append("第 %d 手 · %s：%s" % [hand_number, ["翻前", "翻牌", "转牌", "河牌"][street], message])

func _draw_board_card(for_street: int) -> int:
	if _reserved_board.has(for_street) and not _reserved_board[for_street].is_empty():
		var card: int = _reserved_board[for_street].pop_front()
		if _reserved_board[for_street].is_empty():
			_reserved_board.erase(for_street)
		return card
	return _draw_card()

func _effective_card_text(card: int) -> String:
	if not rank_overrides.has(card):
		return _card_text(card)
	var rank: int = rank_overrides[card]
	var face: String = {11: "J", 12: "Q", 13: "K", 14: "A"}.get(rank, str(rank))
	return ["♠", "♥", "♣", "♦"][int(card / 13)] + face + "（已变点）"

func _ai_choose_draft_skill(view: Dictionary, offers: Array) -> String:
	var hole: Array = view.players[view.player_id].hole
	var best: String = offers[0]
	var best_score := -1.0
	for skill in offers:
		var score := _rng.randf_range(0.0, 0.65)
		if skill in ["four_straight", "red_suits", "ban_five"]:
			score += 0.28
		if skill == "two_wild_rank" and hole.any(func(card): return card % 13 == 0):
			score += 0.85
		if skill == "face_wild_rank" and hole.any(func(card): return card % 13 in [9, 10, 11]):
			score += 0.65
		if skill == "upgrade_aces" and hole.any(func(card): return card % 13 == 12):
			score += 0.35
		if score > best_score:
			best_score = score
			best = skill
	return best

func _draft_ai_skill_plan(view: Dictionary) -> Array:
	var usage: Dictionary = view.skill_usage
	if not usage.can_use:
		return []
	var p: Dictionary = view.players[view.player_id]
	var skill: String = p.generals[0]
	var targets: Array = []
	for other in view.players:
		if other.id != p.id and not other.folded:
			targets.append(other.id)
	var intent := {"skill": skill, "target": -1, "slot": -1, "targets": [], "board_slot": -1, "suit": -1}
	match skill:
		"forecast_board":
			if view.street >= 3:
				return []
		"choose_board_replace":
			if view.board.is_empty():
				return []
			intent.board_slot = _rng.randi_range(0, view.board.size() - 1)
		"suit_count":
			intent.suit = int(p.hole[0] / 13)
		"peek_two":
			if targets.size() < 2:
				return []
			_shuffle(targets)
			intent.targets = targets.slice(0, 2)
		"mimic_hole", "replace_enemy":
			if targets.is_empty():
				return []
			if view.street < 2 and _rng.randf() < 0.4:
				return []
			intent.target = targets[_rng.randi_range(0, targets.size() - 1)]
		"replace_self", "shift_rank":
			if view.street < 2 and _rng.randf() < 0.35:
				return []
			var ranks: Dictionary = p.get("rank_overrides", {})
			var lowest := 15
			for slot in range(p.hole.size()):
				var value: int = ranks.get(p.hole[slot], p.hole[slot] % 13 + 2)
				if value < lowest:
					lowest = value
					intent.slot = slot
	return [intent] if _draft_intent_reason(p.id, intent).is_empty() else []

func _shuffle(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var value = items[i]
		items[i] = items[j]
		items[j] = value

func _draw_card() -> int:
	assert(not _deck.is_empty(), "Physical deck is exhausted")
	return int(_deck.pop_back())

func _unique(items: Array) -> Array:
	var result: Array = []
	for item in items:
		if item not in result:
			result.append(item)
	return result

func _card_text(card: int) -> String:
	var rank: int = card % 13 + 2
	var face: String = {11: "J", 12: "Q", 13: "K", 14: "A"}.get(rank, str(rank))
	return ["♠", "♥", "♣", "♦"][int(card / 13)] + face

func _board_text() -> String:
	var cards: Array[String] = []
	for card in board:
		cards.append(_card_text(card))
	return " ".join(cards)

func _log(message: String) -> void:
	logs.append(message)
	if logs.size() > 300:
		logs.pop_front()

func _fail(message: String) -> bool:
	last_error = message
	return false
