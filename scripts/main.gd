extends Node3D

const GAME_TITLE = "SKYBREAKER ARENA"
const ARENA_RADIUS = 155.0
const PLAYER_COLLISION_RADIUS = 3.1
const PLAYER_SHOT_LIFE = 2.0
const ENEMY_SHOT_LIFE = 4.2
const MAX_SPARKS = 120

var rng = RandomNumberGenerator.new()

var plane_defs = [
	{
		"name": "Neon Dart",
		"tag": "light interceptor",
		"color": Color(0.05, 0.86, 1.0),
		"accent": Color(1.0, 0.18, 0.78),
		"armor": 82.0,
		"shield": 42.0,
		"speed": 52.0,
		"boost": 88.0,
		"turn": 2.2,
		"fire_delay": 0.105,
		"damage": 10.0,
		"style": 0
	},
	{
		"name": "Cinder Whale",
		"tag": "heavy bruiser",
		"color": Color(1.0, 0.32, 0.08),
		"accent": Color(1.0, 0.85, 0.22),
		"armor": 135.0,
		"shield": 35.0,
		"speed": 42.0,
		"boost": 72.0,
		"turn": 1.42,
		"fire_delay": 0.155,
		"damage": 17.0,
		"style": 1
	},
	{
		"name": "Glass Manta",
		"tag": "wide arc dodger",
		"color": Color(0.45, 1.0, 0.72),
		"accent": Color(0.20, 0.55, 1.0),
		"armor": 96.0,
		"shield": 68.0,
		"speed": 46.0,
		"boost": 78.0,
		"turn": 1.82,
		"fire_delay": 0.13,
		"damage": 12.0,
		"style": 2
	},
	{
		"name": "Rivet Comet",
		"tag": "stunt rocket",
		"color": Color(0.95, 0.95, 0.98),
		"accent": Color(0.85, 0.12, 0.18),
		"armor": 76.0,
		"shield": 50.0,
		"speed": 58.0,
		"boost": 96.0,
		"turn": 2.0,
		"fire_delay": 0.12,
		"damage": 11.0,
		"style": 3
	}
]

var state = "hangar"
var paused = false
var plane_index = 0
var player = null
var player_model = null
var camera = null
var hud = null
var hud_label = null
var right_label = null
var menu_label = null
var menu_back = null
var crosshair = null
var damage_flash = null

var arena_root = null
var dynamic_root = null
var obstacles = []

var velocity = Vector3.ZERO
var throttle = 0.55
var hp = 100.0
var shield = 40.0
var boost_heat = 0.0
var fire_timer = 0.0
var rocket_timer = 0.0
var damage_flash_time = 0.0
var no_damage_time = 0.0

var wave = 0
var wave_pause = 0.0
var score = 0
var combo = 1.0
var combo_time = 0.0
var kills = 0
var center_notice = ""
var center_notice_time = 0.0

var enemies = []
var player_shots = []
var enemy_shots = []
var pickups = []
var sparks = []
var mouse_delta = Vector2.ZERO


func _ready():
	rng.randomize()
	_setup_world()
	_create_arena()
	_create_player()
	_create_hud()
	_enter_hangar()


func _unhandled_input(event):
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_delta += event.relative

	if event is InputEventMouseButton and event.pressed:
		if state == "hangar" and event.button_index == MOUSE_BUTTON_LEFT:
			_start_run()
		elif state == "game_over" and event.button_index == MOUSE_BUTTON_LEFT:
			_enter_hangar()

	if event is InputEventKey and event.pressed and not event.echo:
		var key = event.physical_keycode
		if key == 0:
			key = event.keycode

		if key == KEY_ESCAPE:
			_toggle_mouse_capture()
		elif key == KEY_P and state == "playing":
			paused = not paused
			center_notice = "PAUSED" if paused else "FIGHT"
			center_notice_time = 0.7
		elif key == KEY_ENTER or key == KEY_KP_ENTER:
			if state == "playing":
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else:
				_start_run()
		elif key == KEY_TAB and state != "playing":
			_select_plane((plane_index + 1) % plane_defs.size())
		elif key >= KEY_1 and key <= KEY_4:
			_select_plane(clamp(key - KEY_1, 0, plane_defs.size() - 1))


func _process(delta):
	if center_notice_time > 0.0:
		center_notice_time -= delta

	if state == "hangar":
		_update_hangar(delta)
	elif state == "playing":
		if not paused:
			_update_player(delta)
			_update_enemies(delta)
			_update_player_shots(delta)
			_update_enemy_shots(delta)
			_update_pickups(delta)
			_update_sparks(delta)
			_update_wave(delta)
		_update_camera(delta)
	elif state == "game_over":
		_update_game_over(delta)

	_update_hud()


func _setup_world():
	var world_env = WorldEnvironment.new()
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.006, 0.008, 0.025)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.36, 0.48)
	env.ambient_light_energy = 0.8
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_strength = 0.85
	world_env.environment = env
	add_child(world_env)

	var sun = DirectionalLight3D.new()
	sun.name = "Cold Arena Sun"
	sun.rotation_degrees = Vector3(-36.0, 38.0, 0.0)
	sun.light_color = Color(0.78, 0.88, 1.0)
	sun.light_energy = 2.1
	add_child(sun)

	var fill = OmniLight3D.new()
	fill.name = "Hangar Fill"
	fill.position = Vector3(0.0, 28.0, 18.0)
	fill.light_color = Color(0.35, 0.7, 1.0)
	fill.light_energy = 2.5
	fill.omni_range = 90.0
	add_child(fill)

	dynamic_root = Node3D.new()
	dynamic_root.name = "Dynamic"
	add_child(dynamic_root)

	camera = Camera3D.new()
	camera.name = "Chase Camera"
	camera.fov = 74.0
	add_child(camera)
	camera.current = true


func _create_arena():
	arena_root = Node3D.new()
	arena_root.name = "Arena"
	add_child(arena_root)

	var line_mat = _make_material(Color(0.05, 0.45, 0.85, 0.32), Color(0.10, 0.80, 1.0), 1.8, 0.32)
	var mesh = ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, line_mat)
	_add_circle(mesh, ARENA_RADIUS, 0, 0.0)
	_add_circle(mesh, ARENA_RADIUS, 1, 0.0)
	_add_circle(mesh, ARENA_RADIUS, 2, 0.0)
	for offset in [-96.0, -48.0, 48.0, 96.0]:
		var r = sqrt(max(0.0, ARENA_RADIUS * ARENA_RADIUS - offset * offset))
		_add_circle(mesh, r, 0, offset)
		_add_circle(mesh, r, 1, offset)
		_add_circle(mesh, r, 2, offset)
	mesh.surface_end()

	var lines = MeshInstance3D.new()
	lines.name = "Arena Rings"
	lines.mesh = mesh
	arena_root.add_child(lines)

	var core_mat = _make_material(Color(0.02, 0.07, 0.12, 0.40), Color(0.0, 0.35, 0.55), 0.6, 0.35)
	for i in range(14):
		var pos = _random_point_in_shell(50.0, 136.0)
		var radius = rng.randf_range(4.0, 8.5)
		var hazard = Node3D.new()
		hazard.name = "Ion Pylon"
		arena_root.add_child(hazard)
		hazard.global_position = pos
		_add_sphere(hazard, radius * 0.46, Vector3.ZERO, core_mat)
		_add_box(hazard, Vector3(radius * 0.42, radius * 2.0, radius * 0.42), Vector3.ZERO, Vector3(rng.randf_range(-25, 25), rng.randf_range(0, 180), rng.randf_range(-25, 25)), core_mat)
		_add_cylinder(hazard, radius * 0.18, radius * 2.7, Vector3.ZERO, Vector3(90.0, rng.randf_range(0, 180), 0.0), _make_material(Color(0.0, 0.85, 1.0), Color(0.2, 1.0, 1.0), 2.2))
		obstacles.append({"node": hazard, "radius": radius})


func _create_player():
	player = Node3D.new()
	player.name = "Player"
	add_child(player)
	_rebuild_player_model()


func _create_hud():
	hud = CanvasLayer.new()
	hud.name = "HUD"
	add_child(hud)

	var root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.add_child(root)

	hud_label = Label.new()
	hud_label.position = Vector2(18.0, 14.0)
	hud_label.add_theme_font_size_override("font_size", 20)
	hud_label.add_theme_color_override("font_color", Color(0.86, 0.96, 1.0))
	root.add_child(hud_label)

	right_label = Label.new()
	right_label.anchor_left = 1.0
	right_label.anchor_right = 1.0
	right_label.offset_left = -260.0
	right_label.offset_right = -18.0
	right_label.offset_top = 14.0
	right_label.offset_bottom = 160.0
	right_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_label.add_theme_font_size_override("font_size", 18)
	right_label.add_theme_color_override("font_color", Color(0.86, 0.96, 1.0))
	root.add_child(right_label)

	menu_back = ColorRect.new()
	menu_back.anchor_left = 0.5
	menu_back.anchor_right = 0.5
	menu_back.anchor_top = 0.5
	menu_back.anchor_bottom = 0.5
	menu_back.offset_left = -420.0
	menu_back.offset_right = 420.0
	menu_back.offset_top = -230.0
	menu_back.offset_bottom = 250.0
	menu_back.color = Color(0.0, 0.0, 0.0, 0.42)
	root.add_child(menu_back)

	menu_label = Label.new()
	menu_label.anchor_left = 0.5
	menu_label.anchor_right = 0.5
	menu_label.anchor_top = 0.5
	menu_label.anchor_bottom = 0.5
	menu_label.offset_left = -395.0
	menu_label.offset_right = 395.0
	menu_label.offset_top = -214.0
	menu_label.offset_bottom = 235.0
	menu_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	menu_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_label.add_theme_font_size_override("font_size", 24)
	menu_label.add_theme_color_override("font_color", Color(0.92, 0.98, 1.0))
	root.add_child(menu_label)

	crosshair = Label.new()
	crosshair.anchor_left = 0.5
	crosshair.anchor_right = 0.5
	crosshair.anchor_top = 0.5
	crosshair.anchor_bottom = 0.5
	crosshair.offset_left = -24.0
	crosshair.offset_right = 24.0
	crosshair.offset_top = -27.0
	crosshair.offset_bottom = 27.0
	crosshair.text = "+"
	crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	crosshair.add_theme_font_size_override("font_size", 42)
	crosshair.add_theme_color_override("font_color", Color(0.75, 1.0, 1.0, 0.78))
	root.add_child(crosshair)

	damage_flash = ColorRect.new()
	damage_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	damage_flash.color = Color(1.0, 0.05, 0.02, 0.0)
	root.add_child(damage_flash)


func _enter_hangar():
	_clear_dynamic()
	state = "hangar"
	paused = false
	wave = 0
	score = 0
	kills = 0
	combo = 1.0
	combo_time = 0.0
	boost_heat = 0.0
	fire_timer = 0.0
	rocket_timer = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	player.global_position = Vector3.ZERO
	player.rotation = Vector3.ZERO
	velocity = Vector3.ZERO
	_rebuild_player_model()
	camera.global_position = Vector3(0.0, 11.0, 25.0)
	camera.look_at(player.global_position, Vector3.UP)


func _start_run():
	_clear_dynamic()
	state = "playing"
	paused = false
	var plane = plane_defs[plane_index]
	hp = plane["armor"]
	shield = plane["shield"]
	boost_heat = 0.0
	throttle = 0.55
	fire_timer = 0.0
	rocket_timer = 0.0
	wave = 0
	wave_pause = 0.5
	score = 0
	kills = 0
	combo = 1.0
	combo_time = 0.0
	no_damage_time = 0.0
	damage_flash_time = 0.0
	player.global_position = Vector3(0.0, 0.0, 38.0)
	player.rotation = Vector3.ZERO
	velocity = -player.global_transform.basis.z * plane["speed"] * throttle
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	center_notice = "WAVE 1 INCOMING"
	center_notice_time = 1.4


func _select_plane(index):
	plane_index = index
	_rebuild_player_model()
	center_notice = plane_defs[plane_index]["name"]
	center_notice_time = 0.9


func _toggle_mouse_capture():
	if state == "playing":
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			center_notice = "Mouse released. Press Enter or click the game to recapture."
			center_notice_time = 1.8
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _update_hangar(delta):
	player.rotate_y(delta * 0.42)
	player.rotate_x(sin(Time.get_ticks_msec() * 0.0015) * delta * 0.05)
	var target = Vector3(0.0, 10.0, 27.0)
	camera.global_position = camera.global_position.lerp(target, min(1.0, delta * 4.0))
	camera.look_at(player.global_position, Vector3.UP)


func _update_game_over(delta):
	player.rotate_y(delta * 0.25)
	camera.global_position = camera.global_position.lerp(player.global_position + Vector3(0.0, 12.0, 29.0), min(1.0, delta * 2.0))
	camera.look_at(player.global_position, Vector3.UP)
	_update_sparks(delta)


func _update_player(delta):
	var plane = plane_defs[plane_index]
	fire_timer = max(0.0, fire_timer - delta)
	rocket_timer = max(0.0, rocket_timer - delta)
	damage_flash_time = max(0.0, damage_flash_time - delta)
	no_damage_time += delta

	if combo_time > 0.0:
		combo_time -= delta
	else:
		combo = 1.0

	if Input.is_key_pressed(KEY_W):
		throttle += delta * 0.55
	if Input.is_key_pressed(KEY_S):
		throttle -= delta * 0.62
	throttle = clamp(throttle, 0.22, 1.0)

	var roll_input = 0.0
	if Input.is_key_pressed(KEY_A):
		roll_input -= 1.0
	if Input.is_key_pressed(KEY_D):
		roll_input += 1.0

	var vertical_input = 0.0
	if Input.is_key_pressed(KEY_R):
		vertical_input += 1.0
	if Input.is_key_pressed(KEY_F):
		vertical_input -= 1.0

	var yaw_input = 0.0
	if Input.is_key_pressed(KEY_Q) or Input.is_key_pressed(KEY_LEFT):
		yaw_input -= 1.0
	if Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_RIGHT):
		yaw_input += 1.0

	var pitch_input = 0.0
	if Input.is_key_pressed(KEY_UP):
		pitch_input += 1.0
	if Input.is_key_pressed(KEY_DOWN):
		pitch_input -= 1.0
	pitch_input += clamp(-mouse_delta.y * 0.014, -1.25, 1.25)
	yaw_input += clamp(mouse_delta.x * 0.010, -1.15, 1.15)
	mouse_delta = Vector2.ZERO

	var turn = plane["turn"]
	player.rotate_object_local(Vector3.RIGHT, pitch_input * turn * delta)
	player.rotate_object_local(Vector3.UP, -yaw_input * turn * 0.75 * delta)
	player.rotate_object_local(Vector3.FORWARD, -roll_input * turn * 1.18 * delta)

	var boosting = Input.is_key_pressed(KEY_SPACE) and boost_heat < 96.0
	var target_speed = lerp(plane["speed"] * 0.42, plane["speed"], throttle)
	if boosting:
		target_speed = plane["boost"]
		boost_heat = min(100.0, boost_heat + delta * 31.0)
	else:
		boost_heat = max(0.0, boost_heat - delta * 20.0)

	var forward = -player.global_transform.basis.z
	var vertical_speed = plane["speed"] * 0.78
	var desired_velocity = forward * target_speed + Vector3.UP * vertical_input * vertical_speed
	velocity = velocity.lerp(desired_velocity, min(1.0, delta * 3.9))
	player.global_position += velocity * delta

	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_fire_cannons()
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_fire_rocket()

	_apply_player_bounds(delta)
	_apply_obstacle_collisions(delta)

	if no_damage_time > 2.2:
		shield = min(plane["shield"], shield + delta * 8.0)


func _update_camera(delta):
	var forward = -player.global_transform.basis.z
	var up = player.global_transform.basis.y
	var speed_factor = clamp(velocity.length() / plane_defs[plane_index]["boost"], 0.0, 1.0)
	var cam_target = player.global_position - forward * lerp(16.0, 24.0, speed_factor) + up * 6.2
	camera.global_position = camera.global_position.lerp(cam_target, min(1.0, delta * 6.0))
	camera.look_at(player.global_position + forward * 42.0, up)
	camera.fov = lerp(camera.fov, lerp(72.0, 88.0, speed_factor), min(1.0, delta * 3.0))


func _update_wave(delta):
	if enemies.size() == 0:
		wave_pause -= delta
		if wave_pause <= 0.0:
			_spawn_wave()


func _spawn_wave():
	wave += 1
	wave_pause = 0.0
	var count = min(5 + wave * 2, 20)
	for i in range(count):
		var kind = "kite"
		var roll = rng.randf()
		if wave % 5 == 0 and i == 0:
			kind = "carrier"
		elif wave >= 4 and roll < 0.18:
			kind = "brute"
		elif wave >= 2 and roll < 0.42:
			kind = "turret"
		elif wave >= 3 and roll < 0.68:
			kind = "needle"
		_spawn_enemy(kind)

	center_notice = "WAVE %d" % wave
	center_notice_time = 1.2


func _spawn_enemy(kind):
	var stats = _enemy_stats(kind)
	var node = _create_enemy_model(kind)
	dynamic_root.add_child(node)
	node.global_position = _random_point_in_shell(68.0, ARENA_RADIUS * 0.86)
	if node.global_position.distance_to(player.global_position) < 45.0:
		node.global_position = node.global_position.normalized() * 96.0
	node.look_at(Vector3.ZERO, Vector3.UP)
	enemies.append({
		"node": node,
		"kind": kind,
		"hp": stats["hp"] + wave * stats["wave_hp"],
		"speed": stats["speed"],
		"turn": stats["turn"],
		"fire_interval": stats["fire_interval"],
		"fire_timer": rng.randf_range(0.2, stats["fire_interval"]),
		"shot_speed": stats["shot_speed"],
		"value": stats["value"],
		"radius": stats["radius"],
		"color": stats["color"],
		"orbit_axis": _random_unit_vector()
	})


func _update_enemies(delta):
	for i in range(enemies.size() - 1, -1, -1):
		var e = enemies[i]
		var node = e["node"]
		if not is_instance_valid(node):
			enemies.remove_at(i)
			continue

		if e["hp"] <= 0.0:
			_destroy_enemy(i)
			continue

		var to_player = player.global_position - node.global_position
		var dist = max(0.01, to_player.length())
		var dir = to_player / dist
		var kind = e["kind"]
		var move = Vector3.ZERO

		if kind == "turret":
			move = dir.cross(e["orbit_axis"]).normalized() * e["speed"] * 0.55
			if dist < 58.0:
				move -= dir * e["speed"]
		elif kind == "brute":
			var strafe = dir.cross(e["orbit_axis"]).normalized()
			move = dir * e["speed"] * 0.55 + strafe * e["speed"] * 0.35
		elif kind == "carrier":
			var carrier_strafe = dir.cross(e["orbit_axis"]).normalized()
			move = carrier_strafe * e["speed"] * 0.65
			if dist > 105.0:
				move += dir * e["speed"] * 0.35
		else:
			var weave = sin(Time.get_ticks_msec() * 0.002 + i) * 0.8
			move = dir * e["speed"] + dir.cross(e["orbit_axis"]).normalized() * e["speed"] * 0.25 * weave

		node.global_position += move * delta
		_keep_node_inside_arena(node, 10.0)

		var desired_forward = dir
		if move.length() > 0.1 and kind != "turret":
			desired_forward = move.normalized().lerp(dir, 0.45).normalized()
		var current_forward = -node.global_transform.basis.z
		var new_forward = current_forward.lerp(desired_forward, min(1.0, delta * e["turn"])).normalized()
		if new_forward.length() > 0.01:
			node.look_at(node.global_position + new_forward, Vector3.UP)

		e["fire_timer"] -= delta
		if e["fire_timer"] <= 0.0 and dist < 135.0:
			e["fire_timer"] = e["fire_interval"] * rng.randf_range(0.72, 1.26)
			_enemy_fire(e, dir)

		if dist < e["radius"] + PLAYER_COLLISION_RADIUS:
			_damage_player(18.0 * delta + e["radius"] * 0.18)
			var push = (player.global_position - node.global_position).normalized()
			if push.length() < 0.01:
				push = Vector3.UP
			player.global_position += push * 12.0 * delta
			e["hp"] -= 24.0 * delta


func _enemy_fire(enemy, dir):
	var node = enemy["node"]
	var origin = node.global_position - node.global_transform.basis.z * (enemy["radius"] + 0.8)
	var color = enemy["color"]
	if enemy["kind"] == "brute" or enemy["kind"] == "carrier":
		for offset in [-0.16, 0.0, 0.16]:
			var spread = (dir + node.global_transform.basis.x * offset + node.global_transform.basis.y * abs(offset) * 0.35).normalized()
			_spawn_enemy_shot(origin, spread * enemy["shot_speed"], 10.0, color)
	else:
		_spawn_enemy_shot(origin, dir * enemy["shot_speed"], 8.0, color)


func _update_player_shots(delta):
	for i in range(player_shots.size() - 1, -1, -1):
		var shot = player_shots[i]
		var node = shot["node"]
		if not is_instance_valid(node):
			player_shots.remove_at(i)
			continue

		if shot.get("homing", false):
			var target = _closest_enemy(node.global_position)
			if target != null:
				var desired = (target["node"].global_position - node.global_position).normalized() * shot["speed"]
				shot["velocity"] = shot["velocity"].lerp(desired, min(1.0, delta * 4.8))

		node.global_position += shot["velocity"] * delta
		shot["age"] += delta
		var remove_shot = shot["age"] > shot["life"] or node.global_position.length() > ARENA_RADIUS + 40.0

		if not remove_shot:
			for j in range(enemies.size() - 1, -1, -1):
				var e = enemies[j]
				if node.global_position.distance_to(e["node"].global_position) <= e["radius"] + shot["radius"]:
					e["hp"] -= shot["damage"]
					_spawn_sparks(node.global_position, shot["color"], 7)
					if e["hp"] <= 0.0:
						_destroy_enemy(j)
					remove_shot = true
					break

		if remove_shot:
			node.queue_free()
			player_shots.remove_at(i)


func _update_enemy_shots(delta):
	for i in range(enemy_shots.size() - 1, -1, -1):
		var shot = enemy_shots[i]
		var node = shot["node"]
		if not is_instance_valid(node):
			enemy_shots.remove_at(i)
			continue

		node.global_position += shot["velocity"] * delta
		shot["age"] += delta
		var remove_shot = shot["age"] > ENEMY_SHOT_LIFE or node.global_position.length() > ARENA_RADIUS + 30.0
		if not remove_shot and node.global_position.distance_to(player.global_position) < PLAYER_COLLISION_RADIUS + shot["radius"]:
			_damage_player(shot["damage"])
			_spawn_sparks(node.global_position, Color(1.0, 0.22, 0.14), 9)
			remove_shot = true

		if remove_shot:
			node.queue_free()
			enemy_shots.remove_at(i)


func _update_pickups(delta):
	for i in range(pickups.size() - 1, -1, -1):
		var p = pickups[i]
		var node = p["node"]
		if not is_instance_valid(node):
			pickups.remove_at(i)
			continue
		node.rotate_y(delta * 2.4)
		node.rotate_x(delta * 1.1)
		p["age"] += delta
		if node.global_position.distance_to(player.global_position) < PLAYER_COLLISION_RADIUS + 3.8:
			var plane = plane_defs[plane_index]
			if p["kind"] == "repair":
				hp = min(plane["armor"], hp + 32.0)
				center_notice = "REPAIR"
			elif p["kind"] == "shield":
				shield = min(plane["shield"], shield + 36.0)
				center_notice = "SHIELD"
			else:
				boost_heat = max(0.0, boost_heat - 60.0)
				center_notice = "BOOST COOLED"
			center_notice_time = 0.75
			_spawn_sparks(node.global_position, p["color"], 16)
			node.queue_free()
			pickups.remove_at(i)
		elif p["age"] > 18.0:
			node.queue_free()
			pickups.remove_at(i)


func _update_sparks(delta):
	for i in range(sparks.size() - 1, -1, -1):
		var s = sparks[i]
		var node = s["node"]
		if not is_instance_valid(node):
			sparks.remove_at(i)
			continue
		node.global_position += s["velocity"] * delta
		s["velocity"] *= pow(0.08, delta)
		s["life"] -= delta
		node.scale = Vector3.ONE * max(0.02, s["life"] / s["max_life"])
		if s["life"] <= 0.0:
			node.queue_free()
			sparks.remove_at(i)


func _fire_cannons():
	if fire_timer > 0.0:
		return
	var plane = plane_defs[plane_index]
	fire_timer = plane["fire_delay"]
	var forward = -player.global_transform.basis.z
	var muzzle_offsets = [Vector3(-1.55, -0.12, -3.4), Vector3(1.55, -0.12, -3.4)]
	for offset in muzzle_offsets:
		var origin = player.to_global(offset)
		var spread = player.global_transform.basis.x * rng.randf_range(-0.015, 0.015) + player.global_transform.basis.y * rng.randf_range(-0.010, 0.010)
		_spawn_player_shot(origin, (forward + spread).normalized() * 218.0 + velocity * 0.18, plane["damage"], 0.34, plane["accent"], false)


func _fire_rocket():
	if rocket_timer > 0.0:
		return
	rocket_timer = 1.25
	var plane = plane_defs[plane_index]
	var forward = -player.global_transform.basis.z
	var origin = player.to_global(Vector3(0.0, -0.28, -4.2))
	_spawn_player_shot(origin, forward * 154.0 + velocity * 0.25, plane["damage"] * 4.2, 0.75, Color(1.0, 0.92, 0.35), true)


func _spawn_player_shot(origin, shot_velocity, damage, radius, color, homing):
	var node = _shot_node(radius, color, true)
	dynamic_root.add_child(node)
	node.global_position = origin
	player_shots.append({
		"node": node,
		"velocity": shot_velocity,
		"speed": shot_velocity.length(),
		"damage": damage,
		"radius": radius,
		"age": 0.0,
		"life": PLAYER_SHOT_LIFE if not homing else 3.1,
		"color": color,
		"homing": homing
	})


func _spawn_enemy_shot(origin, shot_velocity, damage, color):
	var node = _shot_node(0.46, color, false)
	dynamic_root.add_child(node)
	node.global_position = origin
	enemy_shots.append({
		"node": node,
		"velocity": shot_velocity,
		"damage": damage,
		"radius": 0.46,
		"age": 0.0
	})


func _shot_node(radius, color, friendly):
	var node = MeshInstance3D.new()
	node.name = "Player Bolt" if friendly else "Enemy Bolt"
	var mesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	node.mesh = mesh
	node.material_override = _make_material(color, color, 2.8)
	return node


func _destroy_enemy(index):
	if index < 0 or index >= enemies.size():
		return
	var e = enemies[index]
	var node = e["node"]
	var pos = node.global_position
	var color = e["color"]
	score += int(e["value"] * combo)
	combo = min(4.0, combo + 0.18)
	combo_time = 3.25
	kills += 1
	_spawn_sparks(pos, color, 24 if e["kind"] != "carrier" else 44)
	if rng.randf() < 0.18 or e["kind"] == "carrier":
		_spawn_pickup(pos)
	node.queue_free()
	enemies.remove_at(index)
	if enemies.size() == 0:
		wave_pause = 2.4
		center_notice = "WAVE CLEAR"
		center_notice_time = 1.2


func _spawn_pickup(pos):
	var kinds = ["repair", "shield", "coolant"]
	var kind = kinds[rng.randi_range(0, kinds.size() - 1)]
	var color = Color(0.25, 1.0, 0.38)
	if kind == "shield":
		color = Color(0.25, 0.70, 1.0)
	elif kind == "coolant":
		color = Color(1.0, 0.92, 0.25)
	var node = Node3D.new()
	node.name = "Pickup"
	dynamic_root.add_child(node)
	node.global_position = pos
	_add_sphere(node, 1.85, Vector3.ZERO, _make_material(color, color, 2.5))
	_add_box(node, Vector3(4.8, 0.18, 0.18), Vector3.ZERO, Vector3.ZERO, _make_material(color, color, 1.8))
	_add_box(node, Vector3(0.18, 4.8, 0.18), Vector3.ZERO, Vector3.ZERO, _make_material(color, color, 1.8))
	pickups.append({"node": node, "kind": kind, "age": 0.0, "color": color})


func _spawn_sparks(pos, color, count):
	for i in range(count):
		if sparks.size() >= MAX_SPARKS:
			var old = sparks.pop_front()
			if old.has("node") and is_instance_valid(old["node"]):
				old["node"].queue_free()
		var node = MeshInstance3D.new()
		var mesh = SphereMesh.new()
		var radius = rng.randf_range(0.08, 0.32)
		mesh.radius = radius
		mesh.height = radius * 2.0
		mesh.radial_segments = 8
		mesh.rings = 4
		node.mesh = mesh
		node.material_override = _make_material(color, color, 2.0)
		dynamic_root.add_child(node)
		node.global_position = pos
		var life = rng.randf_range(0.35, 0.9)
		sparks.append({
			"node": node,
			"velocity": _random_unit_vector() * rng.randf_range(9.0, 38.0),
			"life": life,
			"max_life": life
		})


func _damage_player(amount):
	no_damage_time = 0.0
	damage_flash_time = 0.28
	var remaining = amount
	if shield > 0.0:
		var absorbed = min(shield, remaining)
		shield -= absorbed
		remaining -= absorbed
	if remaining > 0.0:
		hp -= remaining
	if hp <= 0.0 and state == "playing":
		_game_over()


func _game_over():
	state = "game_over"
	paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	center_notice = "DOWNED"
	center_notice_time = 1.0
	_spawn_sparks(player.global_position, plane_defs[plane_index]["accent"], 64)


func _apply_player_bounds(delta):
	var dist = player.global_position.length()
	if dist > ARENA_RADIUS:
		var normal = player.global_position.normalized()
		player.global_position = normal * ARENA_RADIUS
		velocity = velocity.slide(normal) - normal * 16.0
		_damage_player(22.0 * delta)
		center_notice = "BOUNDARY BURN"
		center_notice_time = 0.35


func _apply_obstacle_collisions(delta):
	for obstacle in obstacles:
		var node = obstacle["node"]
		var radius = obstacle["radius"] + PLAYER_COLLISION_RADIUS
		var offset = player.global_position - node.global_position
		var dist = offset.length()
		if dist < radius:
			var normal = offset.normalized()
			if normal.length() < 0.01:
				normal = Vector3.UP
			player.global_position = node.global_position + normal * radius
			velocity = velocity.slide(normal) + normal * 24.0
			_damage_player(34.0 * delta)


func _keep_node_inside_arena(node, margin):
	var limit = ARENA_RADIUS - margin
	if node.global_position.length() > limit:
		node.global_position = node.global_position.normalized() * limit


func _closest_enemy(pos):
	var best = null
	var best_dist = INF
	for e in enemies:
		var d = pos.distance_squared_to(e["node"].global_position)
		if d < best_dist:
			best_dist = d
			best = e
	return best


func _clear_dynamic():
	for arr in [enemies, player_shots, enemy_shots, pickups, sparks]:
		for item in arr:
			if item.has("node") and is_instance_valid(item["node"]):
				item["node"].queue_free()
		arr.clear()


func _rebuild_player_model():
	if player_model != null and is_instance_valid(player_model):
		player_model.queue_free()
	player_model = Node3D.new()
	player_model.name = "Plane Model"
	player.add_child(player_model)
	_create_plane_model(player_model, plane_defs[plane_index])


func _create_plane_model(root, plane):
	var body = _make_material(plane["color"], plane["color"], 0.45)
	var accent = _make_material(plane["accent"], plane["accent"], 1.8)
	var dark = _make_material(Color(0.02, 0.025, 0.035), plane["accent"], 0.25)
	var style = plane["style"]

	if style == 0:
		_add_cylinder(root, 0.72, 7.4, Vector3(0.0, 0.0, -0.25), Vector3(90.0, 0.0, 0.0), body)
		_add_sphere(root, 0.95, Vector3(0.0, 0.0, -4.05), body)
		_add_box(root, Vector3(8.7, 0.22, 1.55), Vector3(0.0, -0.05, -0.55), Vector3(0.0, 0.0, -8.0), body)
		_add_box(root, Vector3(3.4, 0.20, 1.1), Vector3(0.0, 0.25, 2.9), Vector3(0.0, 0.0, 18.0), accent)
		_add_box(root, Vector3(0.35, 2.1, 0.95), Vector3(0.0, 1.0, 2.65), Vector3(-14.0, 0.0, 0.0), accent)
	elif style == 1:
		_add_cylinder(root, 1.25, 8.5, Vector3(0.0, 0.0, -0.15), Vector3(90.0, 0.0, 0.0), body)
		_add_box(root, Vector3(10.0, 0.45, 2.0), Vector3(0.0, -0.05, -0.25), Vector3(0.0, 0.0, 0.0), body)
		_add_box(root, Vector3(4.6, 0.50, 1.45), Vector3(0.0, 0.1, 3.0), Vector3(0.0, 0.0, 0.0), accent)
		_add_sphere(root, 1.15, Vector3(0.0, 0.0, -4.6), accent)
		_add_cylinder(root, 0.28, 4.8, Vector3(-2.2, -0.55, -1.6), Vector3(90.0, 0.0, 0.0), dark)
		_add_cylinder(root, 0.28, 4.8, Vector3(2.2, -0.55, -1.6), Vector3(90.0, 0.0, 0.0), dark)
	elif style == 2:
		_add_cylinder(root, 0.7, 6.8, Vector3(0.0, 0.0, -0.35), Vector3(90.0, 0.0, 0.0), body)
		_add_box(root, Vector3(12.5, 0.16, 2.4), Vector3(0.0, -0.08, -0.6), Vector3(0.0, 0.0, 0.0), body)
		_add_box(root, Vector3(7.4, 0.13, 1.1), Vector3(0.0, 0.0, -2.3), Vector3(0.0, 0.0, 0.0), accent)
		_add_cylinder(root, 0.42, 5.2, Vector3(-2.9, -0.18, -0.1), Vector3(90.0, 0.0, 0.0), accent)
		_add_cylinder(root, 0.42, 5.2, Vector3(2.9, -0.18, -0.1), Vector3(90.0, 0.0, 0.0), accent)
		_add_sphere(root, 0.9, Vector3(0.0, 0.0, -3.9), body)
	else:
		_add_cylinder(root, 0.68, 8.0, Vector3(0.0, 0.0, -0.45), Vector3(90.0, 0.0, 0.0), body)
		_add_sphere(root, 0.82, Vector3(0.0, 0.0, -4.55), accent)
		_add_box(root, Vector3(7.6, 0.18, 1.1), Vector3(0.0, -0.08, -0.25), Vector3(0.0, 0.0, -20.0), body)
		_add_box(root, Vector3(3.3, 0.16, 1.1), Vector3(0.0, 0.15, 2.85), Vector3(0.0, 0.0, 28.0), accent)
		_add_box(root, Vector3(0.22, 1.7, 1.0), Vector3(-0.65, 0.82, 2.75), Vector3(0.0, 0.0, -10.0), body)
		_add_box(root, Vector3(0.22, 1.7, 1.0), Vector3(0.65, 0.82, 2.75), Vector3(0.0, 0.0, 10.0), body)

	_add_cylinder(root, 0.22, 1.3, Vector3(-0.62, -0.18, 3.72), Vector3(90.0, 0.0, 0.0), accent)
	_add_cylinder(root, 0.22, 1.3, Vector3(0.62, -0.18, 3.72), Vector3(90.0, 0.0, 0.0), accent)
	var light = OmniLight3D.new()
	light.name = "Engine Glow"
	light.light_color = plane["accent"]
	light.light_energy = 1.45
	light.omni_range = 10.0
	light.position = Vector3(0.0, -0.1, 3.8)
	root.add_child(light)


func _create_enemy_model(kind):
	var node = Node3D.new()
	node.name = kind.capitalize()
	var stats = _enemy_stats(kind)
	var body = _make_material(stats["body"], stats["color"], 0.45)
	var glow = _make_material(stats["color"], stats["color"], 1.9)

	if kind == "kite":
		_add_box(node, Vector3(1.3, 0.65, 3.8), Vector3.ZERO, Vector3.ZERO, body)
		_add_box(node, Vector3(5.6, 0.22, 1.1), Vector3(0.0, 0.0, 0.15), Vector3(0.0, 0.0, 14.0), glow)
		_add_sphere(node, 0.45, Vector3(0.0, 0.0, -2.0), glow)
	elif kind == "needle":
		_add_cylinder(node, 0.38, 5.0, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), body)
		_add_box(node, Vector3(3.2, 0.16, 0.7), Vector3(0.0, 0.0, -0.25), Vector3(0.0, 0.0, -24.0), glow)
		_add_box(node, Vector3(0.18, 2.0, 0.7), Vector3(0.0, 0.45, 1.35), Vector3(0.0, 0.0, 0.0), glow)
	elif kind == "turret":
		_add_sphere(node, 1.35, Vector3.ZERO, body)
		_add_cylinder(node, 0.28, 4.0, Vector3(0.0, 0.0, -1.8), Vector3(90.0, 0.0, 0.0), glow)
		_add_box(node, Vector3(3.2, 0.2, 3.2), Vector3.ZERO, Vector3(0.0, 45.0, 0.0), glow)
	elif kind == "carrier":
		_add_box(node, Vector3(7.2, 1.5, 6.8), Vector3.ZERO, Vector3.ZERO, body)
		_add_sphere(node, 1.7, Vector3(0.0, 0.0, -4.0), glow)
		_add_box(node, Vector3(11.0, 0.36, 2.0), Vector3(0.0, -0.25, 0.3), Vector3.ZERO, body)
		_add_cylinder(node, 0.34, 5.0, Vector3(-2.5, -0.65, -2.2), Vector3(90.0, 0.0, 0.0), glow)
		_add_cylinder(node, 0.34, 5.0, Vector3(2.5, -0.65, -2.2), Vector3(90.0, 0.0, 0.0), glow)
	else:
		_add_box(node, Vector3(3.8, 1.8, 4.2), Vector3.ZERO, Vector3.ZERO, body)
		_add_box(node, Vector3(6.2, 0.32, 1.35), Vector3(0.0, 0.0, -0.3), Vector3.ZERO, glow)
		_add_sphere(node, 1.0, Vector3(0.0, 0.2, -2.55), glow)

	return node


func _enemy_stats(kind):
	if kind == "needle":
		return {
			"hp": 20.0,
			"wave_hp": 2.2,
			"speed": 58.0,
			"turn": 3.3,
			"fire_interval": 1.05,
			"shot_speed": 98.0,
			"value": 145,
			"radius": 2.0,
			"body": Color(0.08, 0.08, 0.12),
			"color": Color(1.0, 0.18, 0.38)
		}
	elif kind == "turret":
		return {
			"hp": 42.0,
			"wave_hp": 3.5,
			"speed": 20.0,
			"turn": 5.0,
			"fire_interval": 0.85,
			"shot_speed": 112.0,
			"value": 175,
			"radius": 2.5,
			"body": Color(0.09, 0.10, 0.15),
			"color": Color(0.75, 0.25, 1.0)
		}
	elif kind == "brute":
		return {
			"hp": 72.0,
			"wave_hp": 5.0,
			"speed": 29.0,
			"turn": 1.4,
			"fire_interval": 1.35,
			"shot_speed": 82.0,
			"value": 260,
			"radius": 3.5,
			"body": Color(0.12, 0.05, 0.04),
			"color": Color(1.0, 0.48, 0.10)
		}
	elif kind == "carrier":
		return {
			"hp": 190.0,
			"wave_hp": 16.0,
			"speed": 18.0,
			"turn": 1.0,
			"fire_interval": 0.95,
			"shot_speed": 90.0,
			"value": 1250,
			"radius": 6.2,
			"body": Color(0.05, 0.07, 0.13),
			"color": Color(0.20, 0.78, 1.0)
		}
	return {
		"hp": 30.0,
		"wave_hp": 2.8,
		"speed": 43.0,
		"turn": 2.4,
		"fire_interval": 1.18,
		"shot_speed": 88.0,
		"value": 110,
		"radius": 2.4,
		"body": Color(0.08, 0.08, 0.11),
		"color": Color(1.0, 0.08, 0.22)
	}


func _update_hud():
	var plane = plane_defs[plane_index]
	if damage_flash != null:
		damage_flash.color = Color(1.0, 0.05, 0.02, clamp(damage_flash_time * 1.35, 0.0, 0.38))

	if state == "playing":
		hud_label.text = "%s | HP %03d/%03d | SHD %03d/%03d | SPD %03d | WAVE %02d | SCORE %06d" % [
			plane["name"],
			int(max(0.0, hp)),
			int(plane["armor"]),
			int(max(0.0, shield)),
			int(plane["shield"]),
			int(velocity.length()),
			wave,
			score
		]
		right_label.text = "Enemies %d\nRocket %.1fs\nHeat %02d%%\nCombo x%.1f" % [
			enemies.size(),
			rocket_timer,
			int(boost_heat),
			combo
		]
		crosshair.visible = not paused
		menu_back.visible = paused
		menu_label.visible = paused or center_notice_time > 0.0 or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
		if paused:
			menu_label.text = "PAUSED\n\nP resumes. Esc releases mouse."
		elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			menu_label.text = "Mouse released\n\nPress Enter or click the game view to recapture."
		else:
			menu_label.text = center_notice
	elif state == "hangar":
		crosshair.visible = false
		menu_back.visible = true
		menu_label.visible = true
		hud_label.text = ""
		right_label.text = ""
		menu_label.text = _hangar_text()
	else:
		crosshair.visible = false
		menu_back.visible = true
		menu_label.visible = true
		hud_label.text = ""
		right_label.text = ""
		menu_label.text = "%s\n\nFinal score: %d\nWaves reached: %d\nKills: %d\n\nEnter returns to the hangar." % [GAME_TITLE, score, wave, kills]


func _hangar_text():
	var text = "%s\n\nSelect a made-up machine, then launch.\n\n" % GAME_TITLE
	for i in range(plane_defs.size()):
		var p = plane_defs[i]
		var marker = "> " if i == plane_index else "  "
		text += "%s%d  %s  [%s]\n" % [marker, i + 1, p["name"], p["tag"]]
	text += "\nEnter or left click: launch\nMouse: steer nose   A/D: roll   Q/E: yaw\nW/S: throttle   R/F: vertical lift/drop\nSpace: boost   LMB: cannons   RMB: rocket\nArrow keys also steer. Esc releases mouse. P pauses."
	return text


func _make_material(albedo, emission_color = Color.BLACK, emission_energy = 0.0, alpha = 1.0):
	var material = StandardMaterial3D.new()
	material.albedo_color = Color(albedo.r, albedo.g, albedo.b, alpha)
	material.metallic = 0.22
	material.roughness = 0.28
	if emission_energy > 0.0:
		material.emission_enabled = true
		material.emission = emission_color
		material.emission_energy_multiplier = emission_energy
	if alpha < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _add_box(parent, size, pos, rot_degrees, material):
	var mesh = BoxMesh.new()
	mesh.size = size
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	parent.add_child(mi)
	mi.position = pos
	mi.rotation_degrees = rot_degrees
	return mi


func _add_sphere(parent, radius, pos, material):
	var mesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	parent.add_child(mi)
	mi.position = pos
	return mi


func _add_cylinder(parent, radius, height, pos, rot_degrees, material):
	var mesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	parent.add_child(mi)
	mi.position = pos
	mi.rotation_degrees = rot_degrees
	return mi


func _add_circle(mesh, radius, plane_id, offset):
	var segments = 144
	for i in range(segments):
		var a = TAU * float(i) / float(segments)
		var b = TAU * float(i + 1) / float(segments)
		var pa = Vector3.ZERO
		var pb = Vector3.ZERO
		if plane_id == 0:
			pa = Vector3(cos(a) * radius, sin(a) * radius, offset)
			pb = Vector3(cos(b) * radius, sin(b) * radius, offset)
		elif plane_id == 1:
			pa = Vector3(cos(a) * radius, offset, sin(a) * radius)
			pb = Vector3(cos(b) * radius, offset, sin(b) * radius)
		else:
			pa = Vector3(offset, cos(a) * radius, sin(a) * radius)
			pb = Vector3(offset, cos(b) * radius, sin(b) * radius)
		mesh.surface_add_vertex(pa)
		mesh.surface_add_vertex(pb)


func _random_unit_vector():
	var y = rng.randf_range(-1.0, 1.0)
	var t = rng.randf_range(0.0, TAU)
	var r = sqrt(max(0.0, 1.0 - y * y))
	return Vector3(cos(t) * r, y, sin(t) * r).normalized()


func _random_point_in_shell(min_radius, max_radius):
	return _random_unit_vector() * rng.randf_range(min_radius, max_radius)
