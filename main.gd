extends Node3D

const TEAM = ["영국·프랑스", "독일·소련"]

class Icon extends Control:
	var color := Color.WHITE
	var lost := false

	func _draw():
		var a = 0.22 if lost else 1.0
		draw_rect(Rect2(Vector2.ZERO, size), Color(Color("f7f4ea"), a))
		draw_rect(Rect2(size.x * 0.28, 0, size.x * 0.56, size.y), Color(color, a))
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, a), false, 2.0)

class Joystick extends Control:
	signal moved(v: Vector2)
	signal released
	var value := Vector2.ZERO
	var held := false
	var color := Color.WHITE

	func _gui_input(e):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			held = e.pressed
			if held:
				_set_value(e.position)
			else:
				value = Vector2.ZERO
				released.emit()
				queue_redraw()
		elif e is InputEventMouseMotion and held:
			_set_value(e.position)

	func _set_value(p: Vector2):
		value = ((p - size / 2) / 60.0).limit_length(1.0)
		moved.emit(value)
		queue_redraw()

	func _draw():
		draw_arc(size / 2, 110, 0, TAU, 48, color, 6)
		draw_circle(size / 2 + value * 64, 48, color)

var erasers: Array[RigidBody3D] = []
var cam := Camera3D.new()
var arrow := Node3D.new()
var ring: MeshInstance3D
var joy := Joystick.new()
var hud := HBoxContainer.new()
var menu_box := VBoxContainer.new()
var again := Button.new()
var game := "classic"
var names: Array = []
var cols: Array = []
var life: Array = []
var homes: Array = []
var waits: Array = []
var on_time := 0.0
var last_p := 0
var after := Callable()
var roll_btn := Button.new()
var flick_btn := Button.new()
var fire := Button.new()
var angle := HSlider.new()
var angle_row := VBoxContainer.new()
var gauge := ProgressBar.new()
var end_box := CenterContainer.new()
var end_label := Label.new()

var turn := 0
var mode := "flick"
var state := "aim"
var score := [0, 0]
var dir := Vector3.FORWARD
var stamina := 1.0
var power := 0.0
var charging := false
var charge_t := 0.0
var still := 0.0
var waited := 0.0
var cam_a := 0.0

func mat(c: Color, unshaded := false) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m

func mesh(parent: Node, shape: Mesh, m: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var o = MeshInstance3D.new()
	o.mesh = shape
	o.material_override = m
	o.position = pos
	parent.add_child(o)
	return o

func box(s: Vector3) -> BoxMesh:
	var b = BoxMesh.new()
	b.size = s
	return b

func body(b: PhysicsBody3D, s: Vector3, friction: float, bounce: float):
	var c = CollisionShape3D.new()
	var sh = BoxShape3D.new()
	sh.size = s
	c.shape = sh
	b.add_child(c)
	var pm = PhysicsMaterial.new()
	pm.friction = friction
	pm.bounce = bounce
	b.physics_material_override = pm
	add_child(b)

func _ready():
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2f5c49")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.5
	var we = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-60, 35, 0)
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	add_child(sun)
	add_child(cam)
	cam.fov = 45

	var desk = StaticBody3D.new()
	desk.position.y = -0.4
	body(desk, Vector3(12, 0.8, 16), 0.45, 0.2)
	mesh(desk, box(Vector3(12, 0.8, 16)), mat(Color("c99a5b")))
	var wood = mat(Color.WHITE)
	wood.albedo_texture = noise_tex(Color("a8743c"), Color("e0b377"), Vector3(8, 0.35, 1), 0.02)
	wood.roughness = 0.6
	var top_plane = PlaneMesh.new()
	top_plane.size = Vector2(12, 16)
	mesh(desk, top_plane, wood, Vector3(0, 0.405, 0))
	for x in [-3, 0, 3]:
		mesh(desk, box(Vector3(0.05, 0.01, 16)), mat(Color("7a5128")), Vector3(x, 0.41, 0))
	var floor_plane = PlaneMesh.new()
	floor_plane.size = Vector2(90, 90)
	mesh(self, floor_plane, mat(Color("376350")), Vector3(0, -7, 0))

	var dark = mat(Color("111111"), true)
	mesh(arrow, box(Vector3(0.18, 0.08, 2.0)), dark, Vector3(0, 0, -1.0))
	var cone = CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.35
	cone.height = 0.8
	mesh(arrow, cone, dark, Vector3(0, 0, -2.4)).rotation_degrees.x = -90
	add_child(arrow)
	var torus = TorusMesh.new()
	torus.inner_radius = 1.35
	torus.outer_radius = 1.55
	ring = mesh(self, torus, mat(Color.WHITE, true))
	ring.scale.y = 0.05

	build_ui()
	setup("classic", 0)
	show_menu()

func noise_tex(a: Color, b: Color, stretch: Vector3, freq: float) -> ImageTexture:
	var noise = FastNoiseLite.new()
	noise.frequency = freq
	var img = Image.create(256, 256, false, Image.FORMAT_RGB8)
	for x in 256:
		for y in 256:
			var t = noise.get_noise_2d(x * stretch.x, y * stretch.y) * 0.5 + 0.5
			img.set_pixel(x, y, a.lerp(b, clampf(t, 0, 1)))
	return ImageTexture.create_from_image(img)

func make_eraser(i: int):
	var e = RigidBody3D.new()
	body(e, Vector3(2, 0.7, 1.1), 1.0, 0.02)
	e.mass = 1.0
	e.can_sleep = false
	e.continuous_cd = true
	e.contact_monitor = true
	e.max_contacts_reported = 8
	e.linear_damp = 0.08
	e.angular_damp = 0.12
	var rubber = mat(Color.WHITE)
	rubber.albedo_texture = noise_tex(Color("e9e3d3"), Color("fbf8ee"), Vector3.ONE, 0.09)
	rubber.uv1_triplanar = true
	rubber.roughness = 0.95
	mesh(e, box(Vector3(2, 0.7, 1.1)), rubber)
	var wrap = mat(cols[i])
	wrap.roughness = 0.35
	mesh(e, box(Vector3(1.2, 0.74, 1.14)), wrap, Vector3(0.25, 0, 0))
	var edge = mat(Color("8a8270"))
	for a in [-1, 1]:
		for b in [-1, 1]:
			mesh(e, box(Vector3(2.01, 0.012, 0.012)), edge, Vector3(0, a * 0.35, b * 0.55))
			mesh(e, box(Vector3(0.012, 0.012, 1.11)), edge, Vector3(a, b * 0.35, 0))
			mesh(e, box(Vector3(0.012, 0.71, 0.012)), edge, Vector3(a, 0, b * 0.55))
	var gold = mat(Color("d8b04a"))
	gold.metallic = 0.6
	gold.roughness = 0.35
	for z in [-0.4, 0.4]:
		mesh(e, box(Vector3(1.21, 0.012, 0.025)), gold, Vector3(0.25, 0.378, z))
	for z in [-0.571, 0.571]:
		for y in [-0.25, 0.25]:
			mesh(e, box(Vector3(1.2, 0.05, 0.005)), mat(Color.WHITE), Vector3(0.25, y, z))
	var white = mat(Color.WHITE)
	mesh(e, box(Vector3(0.9, 0.01, 0.72)), white, Vector3(0.25, 0.374, 0))
	for z in [-0.48, 0.48]:
		mesh(e, box(Vector3(1.21, 0.01, 0.05)), white, Vector3(0.25, 0.372, z))
	for t in [[names[i], 72, -0.08], ["지우개 4B", 32, 0.22]]:
		var l = Label3D.new()
		l.text = t[0]
		l.font_size = t[1]
		l.outline_size = 0
		l.modulate = cols[i]
		l.pixel_size = 0.005
		var flip = -1.0 if team(i) == 1 else 1.0
		l.position = Vector3(0.25, 0.385, t[2] * flip)
		l.rotation_degrees = Vector3(-90, 180 if team(i) == 1 else 0, 0)
		e.add_child(l)
	erasers.append(e)

func setup(kind: String, first: int):
	for e in erasers:
		remove_child(e)
		e.queue_free()
	erasers.clear()
	game = kind
	var war = kind == "war"
	var boss = kind == "boss"
	last_p = 0
	names = ["영국", "독일", "프랑스", "소련"] if war else ["파랑", "빨강"]
	cols = [Color("1e4fb8"), Color("4a4a4a"), Color("1f97c9"), Color("d9302a")] if war else [Color("2563d9"), Color("e0433a")]
	if boss:
		names = ["보스", "파랑", "초록", "주황"]
		cols = [Color("6b2d8f"), Color("2563d9"), Color("2e9e55"), Color("e8862a")]
	life = []
	homes = []
	waits = []
	for i in names.size():
		life.append(3 if kind == "lives" or (boss and i == 0) else 1)
		var x = (-2.5 if i < 2 else 2.5) if war else 0.0
		if boss and i > 0:
			x = (i - 2) * 3.5
		homes.append(Vector3(x, 0.36, -4.5 if team(i) == 1 else 4.5))
		waits.append(0)
		make_eraser(i)
	if boss:
		make_boss(erasers[0])
		homes[0].y = 0.54
	for i in names.size():
		erasers[i].position = homes[i]
	end_box.hide()
	start_turn(first)

func team(i: int) -> int:
	if game == "boss":
		return 0 if i == 0 else 1
	return i % 2

func make_boss(e: RigidBody3D):
	e.mass = 2.5
	for c in e.get_children():
		if c is Label3D:
			c.hide()
	var black = mat(Color.BLACK, true)
	for c in e.get_children():
		if c is MeshInstance3D:
			c.material_override = black
	for c in e.get_children():
		if c is CollisionShape3D:
			c.shape.size *= 1.5
		elif c is Node3D:
			c.position *= 1.5
			c.scale *= 1.5

func place(i: int):
	var h = homes[i]
	var spot = h
	for s in [h, Vector3(0, h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z * 0.55), Vector3(0, h.y, h.z * 0.55), Vector3(3, h.y, h.z * 0.55), Vector3(-3, h.y, h.z * 0.55)]:
		var free = true
		for k in erasers.size():
			if k != i and life[k] > 0 and Vector2(erasers[k].position.x - s.x, erasers[k].position.z - s.z).length() <= 2.3:
				free = false
		if free:
			spot = s
			break
	var e = erasers[i]
	e.global_transform = Transform3D(Basis(), spot)
	e.linear_velocity = Vector3.ZERO
	e.angular_velocity = Vector3.ZERO

func draw_hud():
	for c in hud.get_children():
		hud.remove_child(c)
		c.queue_free()
	for t in 2:
		var panel = PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color("1f2c26")
		sb.set_corner_radius_all(16)
		sb.set_content_margin_all(12)
		sb.set_border_width_all(5)
		sb.border_color = cols[t] if state != "end" and team(turn) == t else Color.TRANSPARENT
		panel.add_theme_stylebox_override("panel", sb)
		hud.add_child(panel)
		var v = VBoxContainer.new()
		v.add_theme_constant_override("separation", 10)
		panel.add_child(v)
		for i in range(names.size()).filter(func(x): return team(x) == t):
			var row = HBoxContainer.new()
			row.alignment = BoxContainer.ALIGNMENT_CENTER
			if i != turn:
				row.modulate.a = 0.65
			v.add_child(row)
			for k in maxi(life[i], 3 if game == "lives" or (game == "boss" and i == 0) else 1):
				var icon = Icon.new()
				icon.custom_minimum_size = Vector2(60, 32)
				icon.color = cols[i]
				icon.lost = k >= life[i]
				row.add_child(icon)

func popup(text: String, button: String, go: Callable):
	state = "end"
	update_buttons()
	end_label.text = text
	menu_box.hide()
	again.text = button
	again.show()
	after = go
	end_box.show()

func show_menu():
	state = "end"
	update_buttons()
	end_label.text = "모드 골라"
	again.hide()
	menu_box.show()
	end_box.show()

func build_ui():
	var layer = CanvasLayer.new()
	add_child(layer)
	var root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme = Theme.new()
	theme.default_font_size = 30
	root.theme = theme
	layer.add_child(root)

	var top = VBoxContainer.new()
	root.add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE, Control.PRESET_MODE_MINSIZE, 12)
	hud.add_theme_constant_override("separation", 16)
	top.add_child(hud)
	var home = Button.new()
	home.text = "모드 바꾸기"
	home.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	home.pressed.connect(show_menu)
	top.add_child(home)

	var bottom = PanelContainer.new()
	root.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	bottom.add_child(h)
	joy.custom_minimum_size = Vector2(240, 240)
	h.add_child(joy)
	var v = VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	var row = HBoxContainer.new()
	v.add_child(row)
	roll_btn.text = "굴리기"
	flick_btn.text = "튕기기"
	for b in [roll_btn, flick_btn]:
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 70
		row.add_child(b)
	gauge.max_value = 1.0
	gauge.step = 0.001
	gauge.show_percentage = false
	gauge.custom_minimum_size.y = 24
	v.add_child(gauge)
	v.add_child(angle_row)
	var al = Label.new()
	al.text = "높이"
	angle_row.add_child(al)
	angle.min_value = 8
	angle.max_value = 60
	angle.value = 30
	angle.custom_minimum_size.y = 40
	angle_row.add_child(angle)
	fire.text = "꾹 눌렀다 떼기"
	fire.custom_minimum_size.y = 80
	angle_row.add_child(fire)

	root.add_child(end_box)
	end_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel = PanelContainer.new()
	end_box.add_child(panel)
	var ev = VBoxContainer.new()
	panel.add_child(ev)
	end_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ev.add_child(end_label)
	again.custom_minimum_size = Vector2(420, 90)
	ev.add_child(again)
	ev.add_child(menu_box)
	for m in [["classic", "기본 모드"], ["lives", "파격적 혜택! 목숨 3개 모드!"], ["war", "세계대전 모드 (2 대 2)"], ["boss", "보스 레이드 (1 대 3)"]]:
		var b = Button.new()
		b.text = m[1]
		b.custom_minimum_size = Vector2(520, 90)
		b.pressed.connect(func():
			score = [0, 0]
			setup(m[0], 0))
		menu_box.add_child(b)

	again.pressed.connect(func():
		end_box.hide()
		after.call())
	roll_btn.pressed.connect(func(): set_mode("roll"))
	flick_btn.pressed.connect(func(): set_mode("flick"))
	fire.button_down.connect(func():
		charging = state == "aim"
		charge_t = 0.0)
	fire.button_up.connect(shoot)
	joy.moved.connect(func(p: Vector2):
		if mode == "flick" and state == "aim" and p.length() > 0.25:
			var s = -1.0 if team(turn) == 1 else 1.0
			dir = Vector3(p.x, 0, p.y).normalized() * s)
	joy.released.connect(func():
		if mode == "roll" and state == "aim" and stamina < 0.95:
			act())

func start_turn(t: int):
	turn = t
	state = "aim"
	stamina = 1.0
	power = 0.0
	charging = false
	var best = 1e9
	for i in erasers.size():
		if team(i) == team(t) or life[i] <= 0:
			continue
		var d = erasers[i].position - erasers[t].position
		d.y = 0
		if d.length() < best:
			best = d.length()
			dir = d.normalized()
	joy.color = cols[t]
	joy.queue_redraw()
	ring.material_override = mat(cols[t], true)
	set_mode("roll")
	draw_hud()

func set_mode(m: String):
	mode = m
	roll_btn.button_pressed = m == "roll"
	flick_btn.button_pressed = m == "flick"
	angle_row.visible = m == "flick"
	update_buttons()

func update_buttons():
	var busy = state != "aim"
	roll_btn.disabled = busy or stamina < 1.0
	var n = waits[turn] if not waits.is_empty() else 0
	flick_btn.disabled = roll_btn.disabled or n > 0
	flick_btn.text = "튕기기 (%d턴 뒤)" % n if n > 0 else "튕기기"
	fire.disabled = busy

func act():
	waits[turn] = 2 if mode == "flick" else maxi(0, waits[turn] - 1)
	state = "moving"
	still = 0.0
	waited = 0.0
	on_time = 0.0
	tipped.clear()
	update_buttons()

func shoot():
	if not charging or state != "aim":
		return
	charging = false
	var e = erasers[turn]
	var v = (5.0 + 15.0 * power) * (0.85 if game == "boss" and turn == 0 else 1.0)
	var a = deg_to_rad(angle.value)
	var spin = 2.0 + 7.0 * power * sin(a)
	e.linear_velocity = dir * v * cos(a) + Vector3.UP * v * sin(a)
	e.angular_velocity = Vector3(dir.z * spin, randf_range(-0.2, 0.2), -dir.x * spin)
	act()

func stacked(t: int, u: int) -> bool:
	return erasers[t].position.y - erasers[u].position.y > 0.22 and erasers[u] in erasers[t].get_colliding_bodies()

func next_turn():
	if game == "boss":
		if turn != 0:
			last_p = turn
			start_turn(0)
			return
		var p = last_p
		while true:
			p = p % 3 + 1
			if life[p] > 0:
				break
		start_turn(p)
		return
	var n = turn
	while true:
		n = (n + 1) % erasers.size()
		if life[n] > 0:
			break
	start_turn(n)

func judge():
	var hits = {}
	var whys: Array[String] = []
	var ko = false
	var mine = team(turn)
	for i in erasers.size():
		if life[i] > 0 and erasers[i].position.y < -1:
			hits[i] = {"by": turn if team(i) != mine else -1, "dmg": 1}
			whys.append("%s 지우개가 떨어졌어" % names[i])
	for t in erasers.size():
		for u in erasers.size():
			if life[t] <= 0 or life[u] <= 0 or team(t) == team(u) or hits.has(t) or hits.has(u) or not stacked(t, u):
				continue
			var full = erasers[t].position.y - erasers[u].position.y > 0.5
			for b in erasers[t].get_colliding_bodies():
				if b is StaticBody3D:
					full = false
			ko = ko or full
			hits[u] = {"by": t, "dmg": 3 if full and game == "lives" else 1}
			whys.append("%s 완벽하게 올라탔어" % names[t] if full else "%s → %s 지우개를 땄어" % [names[t], names[u]])
	if hits.is_empty():
		next_turn()
		return
	for v in hits:
		var by = hits[v].by
		life[v] = maxi(0, life[v] - hits[v].dmg)
		if game == "war" and by >= 0 and life[by] > 0:
			life[by] += 1
	var alive = [false, false]
	for i in erasers.size():
		if life[i] > 0:
			alive[team(i)] = true
	var why = "\n".join(whys)
	var taunt = ""
	for v in hits:
		if life[v] == 0 or erasers[v].position.y < -1:
			taunt = "아웃! 좆밥이노ㅋㅋㅋ"
	if ko:
		taunt = "ㅋㅋㅋ K.O.당했노. 개쳐발렸노"
	if not alive[0] or not alive[1]:
		var w = 0 if alive[0] else (1 if alive[1] else 1 - mine)
		if game == "classic":
			score[w] += 1
			why += "\n파랑 %d : %d 빨강" % [score[0], score[1]]
		var title = (TEAM[w] if game == "war" else (["보스", "도전자"][w] if game == "boss" else names[w])) + " 승리!"
		if taunt != "":
			title = taunt + "\n" + title
		popup(title + "\n" + why, "다음 판 하기", func(): setup(game, 0 if game == "boss" else 1 - w))
	else:
		for v in hits:
			if life[v] > 0:
				place(v)
			else:
				erasers[v].hide()
				erasers[v].process_mode = Node.PROCESS_MODE_DISABLED
		popup(taunt + "\n" + why if taunt != "" else why, "계속하기", next_turn)
	draw_hud()

var tipped := {}

func topple():
	for t in erasers.size():
		var e = erasers[t]
		if life[t] <= 0 or (game == "boss" and t == 0) or tipped.has(t) or e.position.y < 0.45 or e.position.y > 1.2:
			continue
		for a in e.get_colliding_bodies():
			if a is RigidBody3D and a.linear_velocity.length() > 0.4:
				var d = e.position - a.position
				d.y = 0
				d = d.normalized()
				e.angular_velocity += Vector3(d.z, 0, -d.x) * 5.5
				e.linear_velocity += d * 4.5 + Vector3.UP * 2.0
				tipped[t] = true
				break

func _physics_process(delta):
	if erasers.is_empty():
		return
	var e = erasers[turn]
	if mode == "roll" and state == "aim" and joy.held and joy.value.length() > 0.08 and stamina > 0:
		var s = -1.0 if team(turn) == 1 else 1.0
		var p = joy.value * s
		if e.angular_velocity.length() < 1.4 + 2.8 * joy.value.length() and e.global_position.y < 1.4:
			e.apply_torque(Vector3(p.y, 0, -p.x).normalized() * (127.0 if game == "boss" and turn == 0 else 34.0))
		stamina = maxf(0.0, stamina - delta / 2.4)
		update_buttons()
		if stamina == 0:
			act()
	if state == "moving":
		topple()
		waited += delta
		var calm = true
		var on = false
		for i in erasers.size():
			var x = erasers[i]
			if life[i] <= 0:
				continue
			if x.position.y >= -3 and (x.linear_velocity.length() >= 0.15 or x.angular_velocity.length() >= 0.25):
				calm = false
			if x.linear_velocity.length() < 0.8 and x.angular_velocity.length() < 1.5:
				for k in erasers.size():
					if life[k] > 0 and team(i) != team(k) and stacked(i, k):
						on = true
		on_time = on_time + delta if on else 0.0
		still = still + delta if calm else 0.0
		if still > 0.6 or on_time > 0.2 or waited > 7:
			judge()

func _process(delta):
	if charging:
		charge_t += delta
		power = 1.0 - absf(fmod(charge_t * 0.9, 2.0) - 1.0)
	gauge.value = power if mode == "flick" else stamina
	var p = erasers[turn].global_position
	ring.visible = state == "aim"
	ring.position = Vector3(p.x, 0.03, p.z)
	arrow.visible = state == "aim" and mode == "flick"
	arrow.position = p + Vector3.UP * 0.5
	arrow.rotation.y = atan2(-dir.x, -dir.z)
	arrow.scale.z = 1.0 + power
	cam_a = lerpf(cam_a, PI if team(turn) == 1 else 0.0, minf(1.0, delta * 5))
	var size = get_viewport().get_visible_rect().size
	var d = maxf(24.0, 16.0 * size.y / size.x)
	cam.position = Vector3(sin(cam_a) * d * 0.6, d * 0.8, cos(cam_a) * d * 0.6)
	cam.look_at(Vector3.ZERO)
	cam.v_offset = -d * 0.05
