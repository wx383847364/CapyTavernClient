extends Control

const Campaign = preload("res://scripts/story/campaign.gd")
const FontKit = preload("res://scenes/ui/cjk_font.gd")
const GOLD = Color("ffcf79")
const INK = Color("12222a")
const PAPER = Color("fff2d4")
var book: Campaign
var page := ""
var line := 0
var selected := ""
var notice := ""
var retry := false
var tavern := preload("res://scripts/data/tavern_layout.gd").load_layout()

func _ready() -> void:
	book = Campaign.active if Campaign.active != null else Campaign.new()
	Campaign.active = null
	var st := Theme.new()
	st.default_font = FontKit.get_font()
	theme = st
	if not book.state.is_empty():
		retry = book.state.phase == "battle"
	show_page("hub")

func box(rect: Rect2, color: Color) -> void:
	var node := Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(22)
	node.add_theme_stylebox_override("panel",style)
	node.position = rect.position
	node.size = rect.size
	node.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(node)

func label(value: String, x: int, y: int, width: int, px := 30, tint := PAPER) -> void:
	var node := Label.new()
	node.text = value
	node.position = Vector2(x,y)
	node.size.x = width
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	node.add_theme_color_override("font_color",tint)
	node.add_theme_font_size_override("font_size",px)
	node.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(node)

func button(title: String, x: int, y: int, w: int, action: Callable, primary := false) -> Button:
	var node := Button.new()
	node.text = title
	node.position = Vector2(x,y)
	node.size = Vector2(w,68)
	node.add_theme_font_size_override("font_size",26)
	for mode in ["normal","hover","pressed","focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = GOLD if primary else Color("305059")
		if mode != "normal":
			style.bg_color = style.bg_color.lightened(0.2)
		style.set_corner_radius_all(14)
		node.add_theme_stylebox_override(mode,style)
	for key in ["font_color","font_hover_color","font_focus_color","font_pressed_color"]:
		node.add_theme_color_override(key,INK if primary else PAPER)
	node.pressed.connect(action)
	add_child(node)
	return node

func show_page(which: String) -> void:
	page = which
	queue_redraw()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var d := book.state
	var bg := TextureRect.new()
	var path := "res://assets/art/story/road.png"
	if not d.is_empty():
		path = book.art(book.stage())
	bg.texture = load(path)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.size = Vector2(1920,1080)
	bg.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(bg)
	if d.is_empty() or (page=="hub" and d.phase in ["home","end"]) or (page=="outro" and line>=book.stage().get("return_line",999)):
		for layer in tavern.layers + tavern.obstacles:
			var item := TextureRect.new()
			item.texture = load(layer.texture)
			item.position = Vector2(layer.x,layer.y)
			item.mouse_filter = MOUSE_FILTER_IGNORE
			add_child(item)
	box(Rect2(62,50,1796,115),Color("182935ed"))
	label("远征酒馆    /    主线委托",105,82,500,34,GOLD)
	if d.is_empty():
		box(Rect2(145,492,1080,451),Color("152530f0"))
		label("第一章     林道巡防",195,538,950,32,GOLD)
		label("少了一声铃",190,595,930,66)
		label("末班车迟迟没到。窗外只响了一声车铃。",195,715,975)
		if not book.disk.exists() and book.validate().is_empty():
			button("创建主线新档",195,830,360,start,true)
		if not book.error.is_empty():
			label(book.error,585,826,620,25,GOLD)
		button("原版试玩酒馆",1410,73,390,legacy)
		return
	var s := book.stage()
	label("%s   ·   %s     /     Lv.%d" % [d.id,s.title,d.level],605,85,850,32)
	button("关闭指引" if d.guides else "开启指引",1575,73,230,toggle)
	if which == "formation":
		formation()
	elif which in ["route","search"]:
		evidence(which,s)
	elif which == "exit":
		box(Rect2(114,595,1692,352),Color("142530f4"))
		label(s.title + "   ·   目标完成",175,655,1400,43,GOLD)
		label("首通等级  Lv.%d" % s.level,175,745,1000)
		button("出口  ·  回酒馆" if s.home else "出口  ·  前往下一关",1320,825,400,exit_stage,true)
	elif which in ["intro","outro"]:
		dialogue()
	else:
		hub()
	if not notice.is_empty():
		box(Rect2(120,965,1680,75),INK)
		label(notice,160,980,1570,27,GOLD)

func start() -> void:
	book.create()
	show_page("hub")

func legacy() -> void:
	get_tree().change_scene_to_file("res://scenes/tavern/tavern.tscn")

func toggle() -> void:
	save({"guides":not book.state.guides})

func save(fields: Dictionary) -> void:
	notice = "" if book.update(fields) else book.error
	show_page(page)

func hub() -> void:
	var d := book.state
	retry = d.phase=="battle"
	var s := book.stage()
	var finished: bool = d.phase == "end"
	var inspect: bool = d.phase == "inspect"
	box(Rect2(98,217,960,713),Color("172731f0"))
	box(Rect2(1090,217,735,713),Color("172731f0"))
	var location := "酒馆公告板" if d.phase == "home" else "林道营地"
	location = s.get("chapter",location)
	if d.phase == "battle":
		location = "战斗未完成  ·  可从本关重试"
	if inspect:
		location = "物证齐全  ·  核对记录" if s.has("search") else "战斗胜利  ·  调查现场"
	label(location,150,268,862,32,GOLD)
	label(s.ending[0] if finished else s.title,148,339,855,54)
	label(s.ending[1] if finished else s.goal,150,450,820,32)
	var info := "已完成 %d 关   ·   %d 名伙伴" % [d.cleared.size(),d.roster.size()]
	if not d.cleared.is_empty():
		var prev: Dictionary = book.data.stages[d.cleared.back()]
		if prev.join != "":
			info += "   ·   " + str(book.data.roles[prev.join][0]) + "已加入"
	if d.has("record"):
		info += "  ·  " + str(d.record)
	label(info,150,530,850,26,GOLD)
	if d.guides:
		var key := "board" if d.cleared.is_empty() else str(s.get("board_hint",""))
		if d.weapon == "sealed" and d.phase == "home":
			key = "appraise"
		if key != "" and not inspect and not retry and d.get("bag",[]).is_empty():
			label(book.data.guides[key],150,615,840,28)
	if not finished:
		var prompt := "公告板  ·  接取委托" if d.cleared.is_empty() else "继续主线"
		if d.phase == "search":
			prompt = "继续调查"
		if d.phase == "battle":
			prompt = "重试本关"
		if d.phase=="search":
			button(prompt,150,720,470,show_page.bind("search"),true)
		else:
			button(s.action if inspect else prompt,150,720,470,begin.bind("outro" if inspect else "intro"),true)
	if d.phase in ["home","end"]:
		if d.get("sealed",[]).is_empty():
			button("试玩酒馆",655,720,300,legacy)
		if d.weapon != "none":
			var title := "鉴定  ·  未知蓝色武器"
			if d.weapon != "sealed":
				title = "%s  ·  战士普攻 +%d    %s" % [book.data.item.name,book.data.item.bonus,"卸下" if d.weapon=="equipped" else "装备"]
			button(title,150,814,805,weapon)
	elif not inspect:
		button("回酒馆整备",655,720,300,save.bind({"phase":"home"}))
		button("保存并退出主线",150,813,470,legacy)
	if s.has("side") and d.phase in ["home","camp"] and s.side not in d.cleared:
		button("支线 · "+str(book.data.stages[s.side].title),655,813 if d.phase=="camp" else 611,300,side_quest)
	if d.has("resume") and not inspect:
		button("暂缓支线",655,611,300,leave_side)
	if d.phase in ["home","end"]:
		var names := PackedStringArray()
		for item_id in d.get("bag",[]):
			names.append(book.items.item(item_id).name)
		if not d.get("sealed",[]).is_empty():
			button("鉴定护具 ×%d" % d.sealed.size(),655,720,300,appraise,true)
		elif not names.is_empty():
			label("已鉴定  ·  "+" / ".join(names),150,612,493,26,GOLD)
	label("队伍    %d / 4" % d.party.size(),1145,267,570,37,GOLD)
	var row := 0
	for id in book.data.roles:
		var r: Array = book.data.roles[id]
		var y := 368 + row * 105
		if id in d.roster:
			button(("◆  " if id in d.party else "◇  ")+str(r[0]),1145,y,260,party.bind(id),id in d.party).disabled = d.phase not in ["home","end"]
			button(r[2 if d.specs.get(id,false) else 1],1430,y,320,spec.bind(id)).disabled = not d.unlocked or d.phase not in ["home","end"]
		else:
			label("%s    ·    第 %d 场前加入" % [r[0],row+1],1150,y+12,600,28,Color("a7bab7"))
		row += 1
	var note := "酒馆可调整出战成员。进度自动保存。" if d.phase in ["home","end"] else "本趟阵容已锁定。关间可安全退出。"
	if d.unlocked:
		note = "试玩专精切换使用现有两档天赋，寒冰另有独立技能。"
	label(note,1145,825,600,25)

func weapon() -> void:
	save({"weapon":{"sealed":"known","known":"equipped","equipped":"known"}[book.state.weapon]})

func spec(id: String) -> void:
	var specs: Dictionary = book.state.specs.duplicate()
	specs[id] = not specs.get(id,false)
	save({"specs":specs})

func party(id: String) -> void:
	var group: Array = book.state.party.duplicate()
	if id in group:
		if group.size() == 1:
			return
		group.erase(id)
	else:
		group.append(id)
	save({"party":group})

func begin(which: String) -> void:
	line = 0
	notice = ""
	show_page(which)

func dialogue() -> void:
	var lines: Array = book.stage()[page]
	var text := str(lines[line])
	var speaker := text.get_slice("：",0) if text.contains("：") else "远征纪事"
	if text.contains("："):
		text = text.substr(text.find("：")+1)
	box(Rect2(114,595,1692,352),Color("142530f4"))
	label(speaker,177,634,1280,35,GOLD)
	label("%02d   /   %02d" % [line+1,lines.size()],1535,641,210,24)
	label(text,177,707,1550,34)
	button("跳过本段",175,839,250,finish_lines)
	button("下一句" if line+1 < lines.size() else ("继续" if page=="intro" else "前往出口"),1380,839,350,advance,true)

func advance() -> void:
	if line+1 >= book.stage()[page].size():
		finish_lines()
	else:
		line += 1
		show_page(page)

func finish_lines() -> void:
	if page in ["intro","route"]:
		var row := book.stage()
		if row.has("choice") and not book.state.has("route"):
			show_page("route")
			return
		if row.has("search"):
			show_page("search")
			return
		selected = book.state.party.front()
		show_page("formation")
	else:
		show_page("exit")

func evidence(which: String, s: Dictionary) -> void:
	var route := which=="route"
	box(Rect2(140,295,1640,565),INK)
	label(s.title,210,346,1400,46,GOLD)
	var guide := "route" if route else "search"
	label(book.data.guides[guide] if book.state.guides else s.goal,210,438,1460,32)
	var options: Dictionary = s.variants if route else s.search
	var x := 210
	for key in options:
		if route:
			button(options[key].label,x,562,690,choose.bind(key),true)
		else:
			var found: bool = key in book.state.get("found",[])
			button(key,x,562,690,inspect_item.bind(key),not found).disabled = found
			if found:
				label(options[key],x,672,670,30,GOLD)
		x += 790
	button("返回",148,912,260,show_page.bind("hub"))

func choose(key: String) -> void:
	if book.choose(key):
		finish_lines()
	else:
		notice = book.error
		show_page("route")

func inspect_item(key: String) -> void:
	if not book.investigate(key):
		notice = book.error
	elif book.state.phase=="inspect":
		begin("outro")
		return
	show_page("search")

func side_quest() -> void:
	if not book.side_quest():
		notice = book.error
	show_page("hub")

func leave_side() -> void:
	notice = "" if book.leave_side() else book.error
	show_page("hub")

func appraise() -> void:
	notice = "" if book.appraise() else book.error
	show_page("hub")

func exit_stage() -> void:
	if book.complete(book.state.id):
		retry = false
		notice = ""
		show_page("hub")
	else:
		notice = book.error
		show_page("exit")

func formation() -> void:
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.draw.connect(_draw_formation.bind(layer))
	add_child(layer)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box(Rect2(120,215,810,95),INK)
	box(Rect2(1340,495,420,95),INK)
	label(book.data.guides.wall if book.state.guides and "wall" in book.stage().hints else "选择队员，再点击虚线框内的地面调整站位",148,232,1400,32)
	var positions := book.placement()
	for role in book.state.party:
		var pt: Dictionary = positions[role]
		button(book.data.roles[role][0],int(pt.x)-82,int(pt.y)-34,164,select.bind(role),role==selected)
	label("敌人由右上方进入  ↙" if book.stage().has("spawn_y") else "敌人由右侧进入  ←",1370,512,480,32,GOLD)
	button("返回",147,944,210,show_page.bind("hub"))
	button("开始战斗",1410,919,340,fight,true)
	queue_redraw()

func _draw_formation(layer: Control) -> void:
	if page == "formation":
		layer.draw_rect(Rect2(120,365,855,517),Color("20463744"))
		var rect := Rect2(120,365,855,517)
		for i in 4:
			var a := [rect.position,Vector2(rect.end.x,365),rect.end,Vector2(120,rect.end.y)]
			layer.draw_dashed_line(a[i],a[(i+1)%4],GOLD,4,20)

func select(id: String) -> void:
	selected = id
	show_page("formation")

func _unhandled_input(event: InputEvent) -> void:
	if page == "formation" and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var p := get_local_mouse_position()
		if Rect2(120,365,855,517).has_point(p):
			var pos := book.placement()
			pos.erase(selected)
			var point := {"x":clampf(p.x,205,890),"y":clampf(p.y,402,846)}
			if book.overlaps(pos,point):
				return
			pos[selected] = point
			save({"positions":pos})

func fight() -> void:
	if not book.update({"phase":"battle"}):
		notice = book.error
		show_page("formation")
		return
	book.launch()
	get_tree().change_scene_to_file("res://scenes/battle/battle.tscn")
