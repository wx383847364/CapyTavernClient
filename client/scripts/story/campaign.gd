extends RefCounted
## 主线独立存档。只有出口提交能推进关卡，战斗结束先保存调查点。
const Store = preload("res://scripts/data/save_store.gd")
const Items = preload("res://scripts/data/items_table.gd")
const Launch = preload("res://scripts/battle/battle_launch.gd")
const SCENE = "res://scenes/story.tscn"
static var active = null
var data: Dictionary
var state: Dictionary = {}
var disk
var error := ""
var items := Items.new()

func _init(path := "") -> void:
	disk = Store.new(Store.path_from_args() + ".story" if path.is_empty() else path)
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/story/campaign.json"))
	items.load_tables()
	error = validate()
	if not error.is_empty():
		return
	var raw: Dictionary = disk.read_raw()
	if raw.has("missing"):
		return
	if not raw.has("data") or raw.data.get("version") != 1 or not data.stages.has(raw.data.get("id")):
		error = "主线存档无法读取，已保留原文件。"
		return
	state = raw.data
	# 旧版试玩停在已结算的矿口，延续进度，不重发首通。
	if state.phase == "end" and stage().next != "" and state.id in state.cleared:
		state.id = stage().next
		state.phase = "camp"

func validate() -> String:
	var id: String = data.start
	var seen := {}
	while id != "":
		if seen.has(id) or not data.stages.has(id):
			return "主线跳转错误 " + id
		seen[id] = true
		var s: Dictionary = data.stages[id]
		if (s.waves.is_empty() and not s.has("variants") and not s.has("search")) or s.intro.is_empty() or s.outro.is_empty() or not ResourceLoader.exists(art(s)):
			return "缺少场景、波次或对白 " + id
		if s.join != "" and not data.roles.has(s.join):
			return "未知伙伴 " + id
		for wave in s.waves:
			if wave.is_empty():
				return "空波次 " + id
			for key in wave:
				if not data.enemies.has(key):
					return "未知敌人 " + str(key)
		for hint in s.hints:
			if not data.guides.has(hint):
				return "未知指引 " + str(hint)
		id = s.next
	for key in data.stages:
		var row: Dictionary = data.stages[key]
		if row.has("side") and not data.stages.has(row.side):
			return "未知支线 " + row.side
		if row.has("variants") and row.variants.keys().size() < 2:
			return "分路缺失 " + key
		for branch in row.get("variants",{}).values():
			for group in branch.get("waves",[]):
				if group.is_empty():
					return "空波次 " + key
				for enemy in group:
					if not data.enemies.has(enemy):
						return "未知敌人 " + enemy
	return ""

func art(s: Dictionary) -> String:
	return "res://assets/art/story/%s.png" % s.art

func stage() -> Dictionary:
	var row: Dictionary = data.stages[state.id]
	return row.merged(row.get("variants",{}).get(state.get("route",""),{}),true)

func choose(route: String) -> bool:
	var s := stage()
	if not s.has("choice") or state.has("route") or not s.variants.has(route):
		return false
	var learned: Array = state.learned.duplicate()
	learned.append(s.choice)
	return update({"route":route,"learned":learned})

func investigate(key: String) -> bool:
	var s := stage()
	var found: Array = state.get("found",[]).duplicate()
	if not s.get("search",{}).has(key) or key in found:
		return false
	found.append(key)
	return update({"found":found,"phase":"inspect" if found.size()==s.search.size() else "search"})

func side_quest() -> bool:
	var id: String = stage().get("side","")
	if id == "" or id in state.cleared or state.phase not in ["home","camp"]:
		return false
	return update({"id":id,"phase":"camp","resume":state.id})

func leave_side() -> bool:
	if not state.has("resume") or state.phase=="inspect":
		return false
	var draft := state.duplicate(true)
	draft.id = draft.resume
	draft.erase("resume")
	draft.phase = "camp"
	return commit(draft)

func appraise() -> bool:
	if state.phase not in ["home","end"]:
		return false
	var bag: Array = state.get("bag",[]).duplicate()
	bag.append_array(state.get("sealed",[]))
	return update({"bag":bag,"sealed":[]})

func commit(draft: Dictionary) -> bool:
	if disk.write(draft) != OK:
		error = "存档写入失败，请重试。进度未改变。"
		return false
	state = draft
	error = ""
	return true

func update(changes: Dictionary) -> bool:
	return commit(state.merged(changes, true))

func create() -> bool:
	if not state.is_empty() or disk.exists() or not validate().is_empty():
		return false
	return commit({"version":1, "id":data.start, "level":1, "phase":"home", "party":["warrior"],
		"roster":["warrior"], "gear":{"warrior":items.initial_set("warrior")}, "cleared":[],
		"guides":true, "learned":[], "weapon":"none", "specs":{}, "unlocked":false, "positions":{}})

func victory(id: String, positions: Dictionary) -> bool:
	if state.id != id or state.phase != "battle" or stage().waves.is_empty():
		return false
	return update({"phase":"inspect", "positions":positions})

func placement() -> Dictionary:
	var result := {}
	for role in state.party:
		var index: int = state.roster.find(role)
		var fallback: Array = data.formation[index]
		var pt: Dictionary = state.positions.get(role,{"x":fallback[0],"y":fallback[1]})
		if overlaps(result,pt):
			for y in [425,555,685,815]:
				for x in [250,450,650,850]:
					if overlaps(result,pt):
						pt = {"x":x,"y":y}
		result[role] = pt
	return result

func overlaps(points: Dictionary, pt: Dictionary) -> bool:
	for other in points.values():
		if absf(pt.x-other.x)<170 and absf(pt.y-other.y)<76:
			return true
	return false

func complete(id: String) -> bool:
	if state.id != id or state.phase != "inspect" or id in state.cleared:
		return false
	var s := stage()
	var d := state.duplicate(true)
	d.cleared.append(id)
	d.found = []
	if s.has("reward"):
		d.sealed = d.get("sealed",[])
		d.sealed.append("warrior_" + str(s.reward))
	if s.get("optional",false):
		d.record = s.record
		d.id = d.resume
		d.erase("resume")
		d.phase = "camp"
		return commit(d)
	d.level = maxi(int(d.level),int(s.level))
	if s.join != "" and not s.join in d.roster:
		d.roster.append(s.join)
		d.party.append(s.join)
		d.gear[s.join] = items.initial_set(s.join)
	if s.weapon:
		d.weapon = "sealed"
	if s.spec:
		d.unlocked = true
	d.phase = "end" if s.next == "" else ("home" if s.home else "camp")
	if s.next != "":
		d.id = s.next
	return commit(d)

func launch() -> void:
	active = self
	Launch.from_tavern = false
	Launch.formal_sortie = {}
	Launch.autoplay = false
	Launch.fast = false
	Launch.passive = false
	Launch.seed = -1
	Launch.slots = state.party.duplicate()
	while Launch.slots.size() < 4:
		Launch.slots.append("")
	Launch.talents = {}
	Launch.sets = []
	for role in state.party:
		Launch.talents[role] = "t2" if state.specs.get(role,false) else "t1"
	Launch.mage_spec = "mage.frost" if state.specs.get("mage",false) else "mage.fire"

func configure(cfg: Dictionary) -> void:
	var waves := []
	for group in stage().waves:
		var wave := []
		for i in group.size():
			var enemy: Array = data.enemies[group[i]]
			wave.append({"enemy":enemy[0],"story_name":enemy[1],"x":1540 + 60 * (i%2),
				"cycle":data.cycles.get(group[i],[]),"delay":i*stage().get("stagger",0),"y":stage().get("spawn_y",580) + (i - (group.size()-1)*0.5)*76})
		waves.append(wave)
	cfg.wave = waves.pop_front()
	cfg.story_waves = waves
	cfg.story_battle = true
	cfg.story_patterns = data.patterns
	cfg.story_size = state.party.size()
	cfg.time_limit = data.battle_limit
	if stage().has("charge"):
		cfg.story_charge = stage().charge
	if state.party == ["priest"]:
		cfg.classes.priest.attack.kind = "damage"
		cfg.classes.priest.attack.damage = data.solo_priest_attack
		cfg.attack_school.priest = "magic"
	cfg.enemies.elite.spell.name = "裂地斩"
	cfg.enemies.elite.spell.first_at = 1.0
	cfg.enemies.caster.spell.name = "穿林箭"
	if state.weapon == "equipped":
		cfg.classes.warrior.attack.damage += data.item.bonus
	cfg.ally_spawn.merge(placement(),true)
