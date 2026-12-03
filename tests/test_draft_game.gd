extends SceneTree

const Game = preload("res://scripts/core/poker_game.gd")
const Catalog = preload("res://scripts/core/generals.gd")
const Evaluator = preload("res://scripts/core/hand_evaluator.gd")

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		push_error("DRAFT: " + message)

func _run() -> void:
	_test_catalog_and_selection()
	_test_windows_and_reset()
	_test_usage_and_rank_shift()
	_test_forecast_reservation()
	_test_information_skills()
	_test_replacements()
	_test_mimic()
	_test_passive_events_and_current_hand()
	_test_all_in_windows()
	_test_ai_privacy_and_replay()
	_test_complete_matches()
	print("Draft checks: %d, failures: %d" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)

func _new(seed_value: int = 42, automatic: bool = false):
	var game = Game.new()
	game._auto_ai_skills = automatic
	game.start_match([], seed_value, Game.MODE_DRAFT)
	return game

func _select(game, skills: Array) -> void:
	for id in game._contenders():
		var offers: Array = [skills[id]]
		for skill in Catalog.ids(Game.MODE_DRAFT):
			if skill not in offers and offers.size() < 3:
				offers.append(skill)
		game._draft_offers[id] = offers
	for id in game._contenders():
		_expect(game.choose_skill(id, skills[id]), "fixture selects offered skill: " + str(skills[id]))

func _commit(game, plans: Dictionary = {}) -> void:
	_expect(game.phase == "skill_commit", "fixture enters skill commit")
	for id in game._contenders():
		if not game._skill_plans.has(id):
			_expect(game.submit_skill_plan(id, plans.get(id, [])), "commit valid plan for seat %d: %s" % [id, game.last_error])
	var guard := 0
	while game.phase == "skill_resolve" and guard < 10:
		_expect(game.resolve_next_skill(), "resolve draft queue")
		guard += 1
	_expect(guard < 10, "skill window finishes without loop")

func _call_street(game) -> void:
	var guard := 0
	while game.phase == "betting" and guard < 30:
		_expect(game.act("check" if game.legal_actions().can_check else "call"), "call/check street")
		guard += 1
	_expect(guard < 30, "betting street finishes")

func _window(skills: Array, at_street: int = 0):
	var game = _new()
	_select(game, skills)
	for _i in range(at_street):
		_commit(game)
		_call_street(game)
	return game

func _set_cards(game, holes: Array, community: Array) -> void:
	game.board = community.duplicate()
	game._discard.clear()
	game._reserved_board.clear()
	game.rank_overrides.clear()
	var held := community.duplicate()
	for id in range(4):
		game.players[id].hole = holes[id].duplicate()
		held.append_array(holes[id])
	game._deck = []
	for card in range(52):
		if card not in held:
			game._deck.append(card)

func _next_card(game, card: int) -> void:
	_expect(card in game._deck, "forced card is in unused deck")
	game._deck.erase(card)
	game._deck.append(card)

func _changed_count(before: Array, after: Array) -> int:
	var count := 0
	for i in range(mini(before.size(), after.size())):
		if before[i] != after[i]:
			count += 1
	return count

func _test_catalog_and_selection() -> void:
	var catalog: Array = Catalog.get_all(Game.MODE_DRAFT)
	_expect(catalog.size() == 16, "draft catalog has 16 skills")
	var active := 0
	for item in catalog:
		if item.type == "active":
			active += 1
		_expect(item.limit == (2 if item.id == "shift_rank" else (1 if item.type == "active" else 0)), "catalog use limit " + item.id)
	_expect(active == 8, "draft catalog has eight active/eight passive")
	var invalid = Game.new()
	invalid.start_match(["four_straight"], 42, Game.MODE_DRAFT)
	_expect(invalid.players.is_empty() and not invalid.last_error.is_empty(), "draft rejects preselected deck")
	var game = _new()
	_expect(game.phase == "skill_selection" and game.actor == -1 and game.pot == 30, "deal and blinds precede selection")
	_expect(not game.act("call"), "cannot bet before selection")
	for id in range(4):
		var offers: Array = game.skill_choices_for(id)
		_expect(offers.size() == 3 and offers[0] != offers[1] and offers[1] != offers[2] and offers[0] != offers[2], "three distinct offers per player")
		_expect(game.players[id].hole.size() == 2 and game.players[id].generals.is_empty(), "selection has private holes without public chosen skill")
		_expect(game.view_for(id).skill_choices == offers, "view contains own offers")
	_expect(not game.choose_skill(0, "not_offered"), "cannot select unavailable skill")
	var first: String = game.skill_choices_for(0)[0]
	_expect(game.choose_skill(0, first), "select offered skill")
	_expect(game.phase == "skill_selection" and game.players[0].generals.is_empty(), "selected skill hidden until everyone locks")
	_expect(not game.choose_skill(0, first), "cannot select twice")
	var view: Dictionary = game.view_for(1)
	_expect(not view.has("_draft_selected") and not view.has("_draft_offers") and view.players[0].hole.is_empty(), "selection hides opponents' cards, offers, and choice")
	for id in [1, 2, 3]:
		game.choose_skill(id, game.skill_choices_for(id)[0])
	_expect(game.phase == "skill_commit" and game.street == 0 and game.board.is_empty(), "selection opens preflop skill window")
	for p in game.players:
		_expect(p.generals.size() == 1 and p.deck == p.generals and p.draw_pile.is_empty(), "one chosen skill persists publicly")
	_expect(game.debug_validate().is_empty(), "selection conserves cards and chips")

func _test_windows_and_reset() -> void:
	var game = _window(["red_suits", "four_straight", "face_wild_rank", "upgrade_aces"])
	var chosen: Array = []
	for p in game.players:
		chosen.append(p.generals.duplicate())
	for street in range(4):
		_expect(game.phase == "skill_commit" and game.street == street, "window exists before betting street %d" % street)
		_expect(game.board.size() == [0, 3, 4, 5][street], "correct board before skill window")
		_commit(game)
		_expect(game.phase == "betting" and game.actor == (game.bb + 1) % 4 if street == 0 else game.phase == "betting" and game.actor == (game.dealer + 1) % 4, "window resolves before correct betting actor")
		_call_street(game)
		for id in range(4):
			_expect(game.players[id].generals == chosen[id], "no extra skill draws on later streets")
	_expect(game.phase == "showdown" and game.pot == 0, "river betting settles directly without extra fifth window")
	_expect(game.debug_validate().is_empty(), "passive full hand conserves cards/chips")
	game._private_notes[0] = ["old note"]
	game.rank_overrides[game.players[0].hole[0]] = 9
	game._mimic_targets[0] = 1
	game._draft_usage[0] = 1
	game.next_hand()
	_expect(game.phase == "skill_selection" and game.hand_number == 2 and game.dealer == 1, "next hand returns to fresh skill selection")
	_expect(game.rank_overrides.is_empty() and game._mimic_targets.is_empty() and game.private_notes_for(0).is_empty() and game._draft_usage[0] == 0, "per-hand active state resets")
	_expect(game.skill_choices_for(0).size() == 3 and game.players[0].generals.is_empty(), "new hand draws three fresh options")
	_expect(game.debug_validate().is_empty(), "new draft hand conserved")

func _test_usage_and_rank_shift() -> void:
	var game = _window(["shift_rank", "red_suits", "four_straight", "upgrade_aces"])
	var id: int = game.players[0].hole[0]
	game.rank_overrides[id] = 2
	_expect(game.skill_usage_for(0).limit == 2, "rank shift permits two uses per hand")
	_expect(not game.submit_skill_plan(0, [{"skill": "shift_rank", "slot": 0}, {"skill": "shift_rank", "slot": 1}]), "one activation maximum per window")
	_expect(not game.validate_skill_intent(0, {"skill": "shift_rank", "slot": 5}).is_empty(), "invalid own slot rejected")
	_commit(game, {0: [{"skill": "shift_rank", "slot": 0}]})
	_expect(game.rank_overrides[id] in [3, 14] and game.players[0].hole[0] == id, "shift wraps 2 and preserves physical card")
	_expect(game.skill_usage_for(0).used == 1 and game.skill_usage_for(0).remaining == 1, "first shift consumes one use")
	_expect(game.view_for(1).players[0].rank_overrides.is_empty() and not game.view_for(0).players[0].rank_overrides.is_empty(), "point changes private to owner")
	var before: int = game.rank_overrides[id]
	_call_street(game)
	_commit(game, {0: [{"skill": "shift_rank", "slot": 0}]})
	_expect(game.rank_overrides[id] in [wrapi(before - 3, 0, 13) + 2, wrapi(before - 1, 0, 13) + 2], "second shift applies to current adjusted rank")
	_expect(game.skill_usage_for(0).remaining == 0, "second shift exhausts hand quota")
	_call_street(game)
	_expect(not game.submit_skill_plan(0, [{"skill": "shift_rank", "slot": 0}]), "third activation rejected on later street")
	_expect(game.debug_validate().is_empty(), "rank changes never duplicate physical cards")
	var once = _window(["replace_self", "red_suits", "four_straight", "upgrade_aces"])
	_commit(once, {0: [{"skill": "replace_self", "slot": 0}]})
	_call_street(once)
	_expect(once.skill_usage_for(0).remaining == 0 and not once.submit_skill_plan(0, [{"skill": "replace_self", "slot": 0}]), "ordinary active one use across all streets")

func _test_forecast_reservation() -> void:
	var game = _window(["forecast_board", "forecast_board", "replace_self", "red_suits"])
	var count_before: int = game._deck.size()
	_commit(game, {0: [{"skill": "forecast_board"}], 1: [{"skill": "forecast_board"}], 2: [{"skill": "replace_self", "slot": 0}]})
	_expect(game._reserved_board.has(1) and game._reserved_board[1].size() == 3, "preflop forecast reserves three flop cards")
	var reserved: Array = game._reserved_board[1].duplicate()
	_expect(game._deck.size() == count_before - 4, "two forecasters share reservation; replacement draws separate card")
	_expect(game.private_notes_for(0) == game.private_notes_for(1) and game.private_notes_for(0).size() == 1, "forecasters privately see identical next board")
	_expect(game.private_notes_for(2).is_empty() and game.view_for(2).private_notes.is_empty(), "forecast is absent from other players' notes")
	var notes: Array = game.private_notes_for(0)
	notes[0] = "changed externally"
	_expect(game.private_notes_for(0)[0] != "changed externally", "notes are detached copies")
	_expect(game.debug_validate().is_empty(), "reserved cards included in 52-card accounting")
	_call_street(game)
	_expect(game.board == reserved and game._reserved_board.is_empty(), "forecasted cards actually appear despite intervening hole replacement")
	_expect(game.debug_validate().is_empty(), "reservation consumed without lost cards")
	var river = _window(["forecast_board", "red_suits", "four_straight", "upgrade_aces"], 3)
	_expect(not river.validate_skill_intent(0, {"skill": "forecast_board"}).is_empty(), "forecast unavailable at river")
	_expect(not river.submit_skill_plan(0, [{"skill": "forecast_board"}]), "cannot commit forecast at river")

func _test_information_skills() -> void:
	var count_game = _window(["suit_count", "red_suits", "four_straight", "upgrade_aces"])
	_set_cards(count_game, [[0, 14], [2, 3], [17, 18], [32, 46]], [])
	_expect(not count_game.submit_skill_plan(0, [{"skill": "suit_count", "suit": 4}]), "invalid suit rejected")
	_commit(count_game, {0: [{"skill": "suit_count", "suit": 0}]})
	var note: String = count_game.private_notes_for(0)[0]
	_expect("你 1 张" in note and "机器人1 2 张" in note and "机器人2 0 张" in note, "suit count reports physical suits for each player")
	_expect(count_game.private_notes_for(1).is_empty(), "suit count private to caster")
	var peek = _window(["peek_two", "red_suits", "four_straight", "upgrade_aces"])
	_expect(not peek.submit_skill_plan(0, [{"skill": "peek_two", "targets": [1, 1]}]), "peek requires distinct opponents")
	_expect(not peek.submit_skill_plan(0, [{"skill": "peek_two", "targets": [0, 1]}]), "peek cannot include self")
	_commit(peek, {0: [{"skill": "peek_two", "targets": [1, 2]}]})
	_expect(peek.private_notes_for(0).size() == 1 and "机器人1" in peek.private_notes_for(0)[0] and "机器人2" in peek.private_notes_for(0)[0], "peek privately records two selected opponents")
	_expect(peek.view_for(0).players[1].hole.is_empty() and peek.view_for(1).private_notes.is_empty(), "peek does not globally reveal hole cards or private note")
	var scarce = _window(["peek_two", "red_suits", "four_straight", "upgrade_aces"])
	scarce.players[2].folded = true
	scarce.players[3].folded = true
	_expect(not scarce.validate_skill_intent(0, {"skill": "peek_two", "targets": [1, 2]}).is_empty(), "peek disabled with only one remaining opponent")

func _test_replacements() -> void:
	var game = _window(["choose_board_replace", "replace_self", "replace_enemy", "red_suits"])
	_expect(not game.submit_skill_plan(0, [{"skill": "choose_board_replace", "board_slot": 0}]), "board replacement invalid before flop")
	_commit(game)
	_call_street(game)
	_set_cards(game, [[0, 13], [1, 14], [2, 15], [3, 16]], [4, 12, 24])
	var own_before: Array = game.players[1].hole.duplicate()
	var enemy_before: Array = game.players[3].hole.duplicate()
	game.rank_overrides[own_before[0]] = 10
	_commit(game, {0: [{"skill": "choose_board_replace", "board_slot": 0}], 1: [{"skill": "replace_self", "slot": 0}], 2: [{"skill": "replace_enemy", "target": 3}]})
	_expect(game.board[0] != 4 and game.board[1] == 12 and game.board[2] == 24, "selected board slot replaced, not largest card")
	_expect(_changed_count(own_before, game.players[1].hole) == 1 and game.players[1].hole[1] == own_before[1], "self replacement follows chosen slot")
	_expect(not game.rank_overrides.has(own_before[0]), "replacing adjusted card clears its override")
	_expect(_changed_count(enemy_before, game.players[3].hole) == 1, "enemy replacement changes exactly one hidden card")
	_expect(game._discard.size() == 3 and game.debug_validate().is_empty(), "all replacement types preserve unique deck/discards")

func _test_mimic() -> void:
	var game = _window(["mimic_hole", "replace_self", "red_suits", "upgrade_aces"])
	_set_cards(game, [[0, 14], [11, 24], [2, 16], [3, 17]], [])
	_next_card(game, 12)
	var own: Dictionary = game.current_hand_for(0)
	_commit(game, {0: [{"skill": "mimic_hole", "target": 1}], 1: [{"skill": "replace_self", "slot": 0}]})
	_expect(game._mimic_targets[0] == 1 and game.current_hand_for(0).value == own.value, "mimic preview retains own cards before showdown")
	_expect(game.view_for(0).players[1].hole.is_empty(), "mimic does not reveal target cards early")
	while game.phase != "showdown":
		if game.phase == "betting":
			_call_street(game)
		elif game.phase == "skill_commit":
			_commit(game)
		else:
			break
	var expected: Dictionary = Evaluator.evaluate(game.players[1].hole, game.board, [], [], game.rank_overrides)
	_expect(game.players[0].result.value == expected.value and game.players[0].result.copied_from == 1, "mimic uses target final physical cards")
	_expect(game.players[0].hole == [0, 14] and game.debug_validate().is_empty(), "mimic is logical evaluation without duplicating cards")
	var loop = _window(["mimic_hole", "mimic_hole", "red_suits", "upgrade_aces"], 3)
	_set_cards(loop, [[12, 25], [11, 24], [2, 16], [3, 17]], [0, 15, 31, 46, 8])
	_commit(loop, {0: [{"skill": "mimic_hole", "target": 1}], 1: [{"skill": "mimic_hole", "target": 0}]})
	_call_street(loop)
	_expect(loop.players[0].result.value == Evaluator.evaluate([11, 24], loop.board).value and loop.players[1].result.value == Evaluator.evaluate([12, 25], loop.board).value, "mutual mimic resolves physical cards without recursion")

func _test_passive_events_and_current_hand() -> void:
	var redraw = _window(["check_redraw", "red_suits", "four_straight", "upgrade_aces"])
	_commit(redraw)
	redraw.act("call")
	var before_call: Array = redraw.players[0].hole.duplicate()
	redraw.act("call")
	_expect(redraw.players[0].hole == before_call, "calling does not trigger check redraw")
	_call_street(redraw)
	_commit(redraw)
	for _i in range(3):
		redraw.act("check")
	var before_check: Array = redraw.players[0].hole.duplicate()
	redraw.act("check")
	_expect(_changed_count(before_check, redraw.players[0].hole) == 1 and redraw._draft_usage[0] == 0, "checking replaces one hole without using active quota")
	_expect(redraw.debug_validate().is_empty(), "check redraw cards conserved")
	var extra = _window(["flop_all_in_draw", "red_suits", "four_straight", "upgrade_aces"], 1)
	_commit(extra)
	for _i in range(3):
		extra.act("check")
	_expect(extra.actor == 0 and extra.act("all_in"), "flop passive owner explicitly all-ins")
	_expect(extra.players[0].hole.size() == 3 and extra.players[0].all_in and 0 in extra._contenders(), "flop all-in draws third private hole and remains contender")
	_expect(extra.view_for(1).players[0].hole.is_empty(), "third hole remains private")
	_expect(extra.debug_validate().is_empty(), "third hole drawn from actual deck")
	var pre = _window(["red_suits", "four_straight", "upgrade_aces", "flop_all_in_draw"])
	_commit(pre)
	pre.act("all_in")
	_expect(pre.players[3].hole.size() == 2, "preflop all-in cannot draw third hole")
	var aura = _window(["four_straight", "ban_five", "red_suits", "upgrade_aces"], 1)
	_set_cards(aura, [[9, 10], [0, 14], [2, 16], [3, 17]], [11, 12, 20])
	_expect(aura.current_hand_for(0).category == 0, "ban-five aura disables four-card straight flush in current preview")
	aura.players[1].folded = true
	_expect(aura.current_hand_for(0).category == 8, "current preview updates when banning owner folds")
	var changing = _window(["red_suits", "four_straight", "face_wild_rank", "upgrade_aces"], 1)
	_set_cards(changing, [[12, 13], [1, 15], [2, 16], [3, 17]], [4, 7, 21])
	_expect(changing.current_hand_for(0).category == 0, "initial current-hand preview computed")
	_next_card(changing, 25)
	changing._replace_hole(0, 1)
	_expect(changing.current_hand_for(0).category == 1, "current-hand preview immediately updates after replacement")
	changing.rank_overrides[25] = 13
	_expect(changing.current_hand_for(0).category == 0, "current-hand preview immediately updates after point adjustment")

func _test_all_in_windows() -> void:
	var game = _window(["replace_self", "red_suits", "four_straight", "upgrade_aces"])
	_commit(game)
	game.act("all_in")
	for _i in range(3):
		game.act("call")
	for street in [1, 2, 3]:
		_expect(game.phase == "skill_commit" and game.street == street, "all-in runout stops at each skill window")
		if street == 1:
			_expect(game.skill_usage_for(0).can_use, "all-in player retains active-skill access")
			_commit(game, {0: [{"skill": "replace_self", "slot": 0}]})
		else:
			_commit(game)
	_expect(game.phase == "showdown" and game.board.size() == 5 and game.pot == 0, "all-in resolves after four windows and river")
	_expect(game.debug_validate().is_empty(), "all-in active runout conserves 4000 chips/52 cards")

func _test_ai_privacy_and_replay() -> void:
	var game = _new(550, true)
	var selections: Dictionary = game._draft_selected.duplicate(true)
	_expect(selections.size() == 3, "AI locks draft choices before human")
	game.choose_skill(0, game.skill_choices_for(0)[0])
	for id in [1, 2, 3]:
		_expect(game._draft_selected[id] == selections[id], "human choice does not affect locked AI draft")
	var plans: Dictionary = game._skill_plans.duplicate(true)
	game.submit_skill_plan(0, [])
	for id in [1, 2, 3]:
		_expect(game._skill_plans[id] == plans[id], "human plan does not affect locked AI plan")
	var private_game = _window(["peek_two", "red_suits", "four_straight", "upgrade_aces"])
	var rng_state: int = private_game._rng.state
	var decision: Array = private_game._draft_ai_skill_plan(private_game.view_for(0))
	private_game.players[1].hole = [12, 25]
	private_game.players[2].hole = [11, 24]
	private_game._private_notes[1] = ["hidden information"]
	private_game._rng.state = rng_state
	_expect(private_game._draft_ai_skill_plan(private_game.view_for(0)) == decision, "AI plan independent of hidden opponent cards/notes")
	var a = _new(801, true)
	var b = _new(801, true)
	_expect(a._draft_offers == b._draft_offers and a._draft_selected == b._draft_selected and a._deck == b._deck, "same seed replays offers, AI picks, physical deck")

func _test_complete_matches() -> void:
	for seed_value in [7, 19, 42, 151, 509, 8001, 19552, 40993]:
		var game = _new(seed_value, true)
		var steps := 0
		while game.phase != "match_over" and steps < 100000:
			var errors: Array = game.debug_validate()
			_expect(errors.is_empty(), "seed %d step %d: %s" % [seed_value, steps, errors])
			if not errors.is_empty():
				break
			match game.phase:
				"skill_selection":
					_expect(game.choose_skill(0, game.skill_choices_for(0)[0]), "seed human chooses offered skill")
				"skill_commit":
					_expect(game.submit_skill_plan(0, game._draft_ai_skill_plan(game.view_for(0))), "seed human commits own-info policy")
				"skill_resolve":
					_expect(game.resolve_next_skill(), "seed resolves queue")
				"betting":
					_expect(game.play_ai_turn(), "seed policy makes legal bet")
				"showdown":
					game.next_hand()
				_:
					_expect(false, "unexpected draft phase " + game.phase)
					break
			steps += 1
		_expect(game.phase == "match_over" and steps < 100000, "seed %d reaches complete match in bounded steps" % seed_value)
		_expect(game.debug_validate().is_empty(), "seed final conservation")
		print("Draft seed %d: %d steps, %d hands" % [seed_value, steps, game.hand_number])
