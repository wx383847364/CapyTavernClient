extends RefCounted
## 战斗单位按显示快照和已发生的战斗事件推进同一条 Spine 轨道。

const CharacterSpine := preload("res://scripts/character_spine.gd")
const ATTACK_WINDUP := 0.18
const ATTACK_MAX_SCALE := 1.6
# 盗贼第 010 帧第一次刺向目标，末尾沿用现有 670 ms 的收刀姿势。
const ROGUE_CONTACT_FRAME := 0.1675
const ROGUE_LAST_FRAME := 0.67

var sprite: Node2D
var _role: String
var _path: String
var _animation := ""
var _attack_name: String
var _attack_seq := 0
var _elapsed := 0.0
var _action_duration := 0.0
var _action_rate := 1.0
var _action_facing := 1
var _reading_cast := false
var _cast_facing := 1
var _loop_request := ""
var _rogue_track: Object
var _rogue_started_at := -1.0
# 只测量一次站姿；武器、倒地、动作切换和镜像不会更新头顶参考。
var _source_bounds := Rect2()
var _head_top: float


## 加载该职业的单套序列，以站姿定尺；单位反馈继续由父层绘制。
func attach(body: Node2D, role: String, spine: Dictionary) -> bool:
	sprite = CharacterSpine.create(role, spine)
	if sprite == null:
		return false
	_role = role
	_path = String(spine["asset_path"])
	_attack_name = String(spine.get("attack_animation", "attack"))
	_source_bounds = sprite.call("get_skeleton").call("get_bounds")
	if _source_bounds.size.y <= 0.0:
		var source_height := CharacterSpine.SOURCE_HEIGHT
		_source_bounds = Rect2(-source_height * 0.5, -source_height, source_height, source_height)
	_head_top = float(CharacterSpine.HEAD_TOP.get(role, _source_bounds.position.y))
	sprite.show_behind_parent = true
	body.add_child(sprite)
	return true


## 头顶采用站姿基准，位置根据当前显示脚点更新。
func head_top(unit: Dictionary, spine: Dictionary) -> Vector2:
	var size := CharacterSpine.display_scale(_role, float(unit["radius"]), spine)
	return (unit["pos"] as Vector2) + Vector2(0.0, _head_top * size)


## 点选用固定站姿轮廓；镜像只翻 X，Y 与父层文字保持正向。
func display_bounds(unit: Dictionary, spine: Dictionary) -> Rect2:
	var size := CharacterSpine.display_scale(_role, float(unit["radius"]), spine)
	var bounds := _source_bounds
	if float(sprite.call("get_skeleton").call("get_scale_x")) < 0.0:
		bounds.position.x = -bounds.end.x
	return Rect2((unit["pos"] as Vector2) + bounds.position * size, bounds.size * size)


## 倒地动作一旦播放就保持最后一帧，场景离开时统一释放。
func shows_death() -> bool:
	return _animation == "death"


## 消费真实动作和脚点。盗贼试点按模拟进度取帧，其他动作沿用 Spine 播放时钟。
func advance(unit: Dictionary, attack: Dictionary, reactions: Dictionary, delta: float, paused: bool, spine: Dictionary) -> void:
	var motion: Dictionary = unit["motion"]
	var facing: int = motion.get("preview_facing", motion["facing"])
	var moving: bool = motion["moving"]
	var cast_pose := not paused and reactions.has("cast_facing")
	var changed := false
	var swing: Dictionary = unit.get("rogue_swing", {})
	if not paused:
		var leaving_swing: bool = _rogue_track != null and (swing.is_empty() or not unit["alive"])
		if leaving_swing:
			# 取消前摇或主动走位后，跳过旧的固定起手保护，马上回到新的动作。
			_rogue_track = null
			_elapsed = _action_duration
		var was_reading := _reading_cast
		_reading_cast = (was_reading or cast_pose) and not unit["cast"].is_empty()
		if cast_pose:
			_cast_facing = int(reactions["cast_facing"])
		if cast_pose or _reading_cast:
			facing = _cast_facing
		if was_reading and not _reading_cast and not cast_pose and _animation == "cast":
			# 主动移动或施法中断时立即让出剩余读条动作，恢复跑步或待机。
			_elapsed = _action_duration
		if not unit["alive"]:
			if reactions.has("death") and not shows_death():
				var duration := CharacterSpine.animation_duration(sprite, _role, _path, "death")
				if duration > 0.0:
					_play("death", facing, duration)
					changed = true
		else:
			if not swing.is_empty() and float(swing["started_at"]) != _rogue_started_at:
				_rogue_started_at = float(swing["started_at"])
				_attack_seq = maxi(_attack_seq, int(attack.get("seq", 0)))
				var duration := CharacterSpine.animation_duration(sprite, _role, _path, _attack_name)
				if duration > 0.0:
					_rogue_track = _play(_attack_name, facing, duration)
			if _rogue_track == null:
				changed = _advance_alive(attack, reactions, facing, moving, "stun" in unit["statuses"], delta, leaving_swing and moving)

	sprite.position = unit["pos"]
	sprite.scale = Vector2.ONE * CharacterSpine.display_scale(_role, float(unit["radius"]), spine)
	# 缺 cast 资源也在施法当帧翻面；保持续播的普攻轨道不会弹回旧朝向。
	var display_facing := facing
	if shows_death():
		display_facing = _action_facing
	elif _animation == _attack_name:
		if cast_pose or _reading_cast:
			if not changed:
				_action_facing = facing
		else:
			display_facing = motion.get("preview_facing", _action_facing)
	sprite.call("get_skeleton").call("set_scale_x", float(display_facing))
	if _rogue_track != null and not paused:
		# 接触姿势与反馈同帧，低渲染帧率跳过多个模拟步时也先画出这一下。
		var progress := float(swing["progress"])
		var source_time := lerpf(0.0, ROGUE_CONTACT_FRAME - 0.00002, progress)
		if swing["recovery"]:
			source_time = ROGUE_CONTACT_FRAME if reactions.has("rogue_contact") else lerpf(ROGUE_CONTACT_FRAME, ROGUE_LAST_FRAME, progress)
		CharacterSpine.seek(sprite, _rogue_track, source_time + 0.00001)
	elif changed or paused:
		# 应用起手帧或显示变换，暂停和动作首帧都不推进时序。
		CharacterSpine.advance(sprite, 0.0)
	elif _action_duration > 0.0:
		# 单次动作到末尾后停止推进，倒地与缺循环素材都可以保留有效画面。
		var step := minf(delta, maxf(0.0, _action_duration - _elapsed))
		_elapsed += step
		CharacterSpine.advance(sprite, step * _action_rate)
	elif _animation == "run":
		CharacterSpine.advance(sprite, delta * float(spine.get("run_speed", 1.0)))
	else:
		CharacterSpine.advance(sprite, delta)


## 按真实事件选择动作；精英按素材节奏挥斧，冷却的剩余时间回到待机或跑步。
func _advance_alive(attack: Dictionary, reactions: Dictionary, facing: int, moving: bool, stunned: bool, delta: float, skip_hit: bool) -> bool:
	var seq := int(attack.get("seq", 0))
	var attack_duration := 0.0
	if seq > _attack_seq:
		_attack_seq = seq
		attack_duration = CharacterSpine.animation_duration(sprite, _role, _path, _attack_name)
	var hit := CharacterSpine.animation_duration(sprite, _role, _path, "hit") if reactions.has("hit") and not skip_hit else 0.0
	var cast := CharacterSpine.animation_duration(sprite, _role, _path, "cast") if reactions.has("cast") else 0.0
	if hit > 0.0:
		_play("hit", facing, hit)
		return true
	if _animation == "hit" and _elapsed < _action_duration:
		return false
	if stunned:
		if _animation == "stun":
			return false
		var stun := CharacterSpine.animation_duration(sprite, _role, _path, "stun")
		if stun > 0.0:
			# 眩晕结束前保留素材的末帧，退出状态后回到实际移动或待机。
			_play("stun", facing, stun)
			return true
	if cast > 0.0:
		_play("cast", facing, cast)
		return true
	if _animation == "cast" and (_reading_cast or _elapsed < _action_duration):
		return false
	if attack_duration > 0.0:
		var rate := minf(ATTACK_MAX_SCALE, attack_duration / float(attack["interval"]))
		if _role == "elite":
			# 普攻间隔长于素材时保留源帧时长，避免每张整帧停留约四分之一秒。
			rate = maxf(1.0, rate)
		_play(_attack_name, int(attack["facing"]), attack_duration, rate)
		return true
	if _animation == _attack_name and _elapsed < _action_duration:
		# 普攻沿用起手保护，起手结束后允许移动切回跑步。
		var next_elapsed := _elapsed + delta
		if next_elapsed < _action_duration and (not moving or next_elapsed < ATTACK_WINDUP):
			return false
	var next := "run" if moving else "idle"
	if next == _loop_request:
		return false
	_loop_request = next
	if next == _animation:
		return false
	if CharacterSpine.animation_duration(sprite, _role, _path, next) > 0.0:
		_play(next, facing)
		_loop_request = next
		return true
	return false


## 用统一播放入口换动作，返回可按源时刻取帧的 Spine 轨道。
func _play(name: String, facing: int, duration: float = 0.0, rate: float = 1.0) -> Object:
	_animation = name
	_elapsed = 0.0
	_action_duration = duration / rate
	_action_rate = rate
	_action_facing = facing
	_loop_request = ""
	return CharacterSpine.play(sprite, name, duration == 0.0)


## 当帧隐藏该职业节点，再在帧末释放。
func detach() -> void:
	sprite.hide()
	sprite.queue_free()
