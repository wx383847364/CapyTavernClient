extends SceneTree

const Campaign = preload("res://scripts/story/campaign.gd")


func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	for route in ["old","new"]:
		await run_path(route)
	print("STORY_CHECK_OK")
	quit()

func run_path(route: String) -> void:
	var path := "user://story_test_%s.json" % Time.get_ticks_usec()
	var book := Campaign.new(path)
	assert(book.error.is_empty())
	assert(book.create())
	assert(not book.create())
	var ids := ["1-1","1-2","1-3","1-4","2-1","2-2","2-3","2-4"]
	if route=="old":
		ids.append("2-支")
	ids.append_array(["2-5","2-6","3-1"])
	for id in ids:
		book = Campaign.new(path)
		if id=="2-支":
			assert(book.side_quest())
			book = Campaign.new(path)
			assert(book.stage().waves[0][0]=="pupil")
		assert(book.state.id == id)
		if id=="3-1":
			assert(book.state.level==8 and book.state.bag.size()==2)
			assert(book.state.phase=="home")
		if id=="2-3":
			assert(book.state.route==route)
		if id=="2-5" and route=="new":
			assert(book.side_quest())
			assert(book.stage().waves[0].size()==3)
			assert(book.leave_side() and book.state.id=="2-5")
		assert(book.state.party.size() == mini(4,book.state.cleared.size()+1))
		if id == "2-1":
			assert(book.state.unlocked and book.state.level==4)
		Campaign.active = book
		change_scene_to_file(Campaign.SCENE)
		await scene_changed
		current_scene.begin("intro")
		current_scene.finish_lines()
		if id=="2-2":
			assert(current_scene.page=="route")
			current_scene.choose(route)
			assert(not book.choose(route))
		if id=="2-4":
			assert(current_scene.page=="search")
			current_scene.inspect_item("过磅单")
			assert(Campaign.new(path).state.found==["过磅单"])
			current_scene.inspect_item("货箱封条")
			assert(current_scene.page=="outro")
			current_scene.finish_lines()
			current_scene.exit_stage()
			continue
		assert(current_scene.page=="formation")
		current_scene.fight()
		await scene_changed
		if id in ["1-4","2-6"]:
			current_scene.sim.retreat()
			current_scene._back_to_main()
			await scene_changed
			var restored := Campaign.new(path)
			assert(restored.state.phase=="battle" and restored.state.party.size()==4)
			assert(id not in restored.state.cleared)
			current_scene.fight()
			await scene_changed
		var battle = current_scene
		battle.events.echo_stdout = false
		var casts := {}
		for i in 15000:
			if battle.sim.finished:
				break
			if i%30 == 0:
				var foes = battle.sim.living("enemy")
				for foe in foes:
					if not foe.cast.is_empty():
						casts[foe.cast.skill_id] = true
				for ally in battle.sim.living("ally"):
					battle.controller.select_slot(ally.slot)
					var target = battle.sim.living("ally")[0] if ally.kind=="priest" else foes[0]
					if ally.manual_target_id != target.id:
						battle.controller.player_right_click(target.pos,target.id)
				battle._story_tick()
			battle.sim.step(battle._tick)
		if id=="2-6":
			assert(casts.has_all(["fog","spear","mark"]))
		print("STORY ",id," ",battle.sim.result," ",battle.sim.time," ",casts)
		if battle.sim.result!="win":
			quit(1)
			return
		battle._back_to_main()
		await scene_changed
		assert(book.state.phase=="inspect")
		current_scene.begin("outro")
		current_scene.finish_lines()
		book.disk.fail_next_write = true
		current_scene.exit_stage()
		assert(book.state.phase=="inspect")
		current_scene.exit_stage()
		assert(not book.complete(id))
		if id in ["2-3","2-6"]:
			assert(book.state.phase=="home")
			current_scene.appraise()
			assert(book.state.sealed.is_empty())
		if id=="2-1" and route=="old":
			assert(book.update({"phase":"end","id":"2-1"}))
		if id=="1-1":
			current_scene.weapon()
			current_scene.weapon()
			assert(book.state.weapon=="equipped")
	assert(book.state.phase=="end")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
