extends "res://main.gd"

# 서버를 올린 뒤 이 주소만 바꿔. https:// 대신 wss:// 로 써.
var server_url := "wss://YOUR-SERVER.onrender.com"

var ws: WebSocketPeer
var role := ""        # "" 한 폰, "h" 방장, "g" 참가자
var picking := false
var hello := {}
var kind := "classic"
var started := false
var send_t := 0.0
var rd := 0
var pop = null
var pop_n := 0
var shown := 0
var targets: Array = []
var online_box := VBoxContainer.new()
var code_edit := LineEdit.new()

func mine() -> bool:
	return role == "" or team(turn) == (0 if role == "h" else 1)

func msg_out(m: Dictionary):
	if ws and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(m))

func build_ui():
	super()
	var holder = menu_box.get_parent()
	holder.add_child(online_box)
	var mk = Button.new()
	mk.text = "온라인 방 만들기"
	mk.custom_minimum_size.y = 90
	mk.pressed.connect(func():
		picking = true
		online_box.hide()
		end_label.text = "모드 골라 (방 만든 사람이 정해)")
	online_box.add_child(mk)
	code_edit.placeholder_text = "초대코드 4자리"
	code_edit.max_length = 4
	code_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_edit.custom_minimum_size.y = 80
	online_box.add_child(code_edit)
	var jn = Button.new()
	jn.text = "방 입장"
	jn.custom_minimum_size.y = 90
	jn.pressed.connect(func():
		if code_edit.text.length() == 4:
			open_socket("g", {"k": "join", "code": code_edit.text}))
	online_box.add_child(jn)

func waiting(text: String):
	state = "end"
	update_buttons()
	end_label.text = text
	menu_box.hide()
	online_box.hide()
	again.text = "취소"
	again.show()
	after = show_menu
	end_box.show()

func open_socket(r: String, first_msg: Dictionary):
	ws = WebSocketPeer.new()
	if ws.connect_to_url(server_url) != OK:
		fail("서버 주소가 이상해")
		return
	role = r
	hello = first_msg
	started = false
	waiting("서버에 연결 중\n(처음엔 1분쯤 걸릴 수 있어)")

func fail(why: String):
	show_menu()
	end_label.text = why

func show_menu():
	if ws:
		ws.close()
		ws = null
	role = ""
	picking = false
	pop = null
	joy.mouse_filter = Control.MOUSE_FILTER_STOP
	super()
	online_box.show()

func setup(k: String, first: int):
	if picking:
		picking = false
		kind = k
		open_socket("h", {"k": "create"})
		return
	rd += 1
	pop = null
	online_box.hide()
	super(k, first)

func popup(text: String, button: String, go: Callable):
	online_box.hide()
	if role == "h":
		pop_n += 1
		pop = {"t": text, "b": button, "n": pop_n}
		super(text, button, func():
			pop = null
			go.call())
	else:
		super(text, button, go)

func update_buttons():
	super()
	if not mine():
		roll_btn.disabled = true
		flick_btn.disabled = true
		fire.disabled = true
	if role != "":
		joy.mouse_filter = Control.MOUSE_FILTER_STOP if mine() else Control.MOUSE_FILTER_IGNORE

func act():
	if role == "g":
		if mode == "roll":
			msg_out({"k": "rel"})
		return
	super()

func shoot():
	if role != "g":
		super()
		return
	if not charging or state != "aim":
		return
	charging = false
	msg_out({"k": "shot", "pw": power, "a": angle.value, "d": [dir.x, dir.z]})
	state = "moving"
	update_buttons()

func receive(m: Dictionary):
	match m.get("k", ""):
		"code":
			waiting("초대코드 %s\n친구가 들어오면 시작해" % m.code)
		"error":
			fail(m.why)
		"left":
			fail("상대가 나갔어")
		"start":
			started = true
			shown = 0
			if role == "h":
				score = [0, 0]
				setup(kind, 0)
			else:
				rd = -1
		"ok":
			if role == "h" and pop != null and int(m.n) == pop.n:
				end_box.hide()
				after.call()
		"in", "rel", "shot":
			if role == "h" and not mine() and state == "aim":
				guest_input(m)
		"s":
			if role == "g":
				apply(m)

func guest_input(m: Dictionary):
	if m.k == "in":
		if m.md != mode and stamina >= 1.0 and (m.md == "roll" or waits[turn] == 0):
			set_mode(m.md)
		joy.value = Vector2(m.j[0], m.j[1])
		joy.held = m.h
		dir = Vector3(m.d[0], 0, m.d[1]).normalized()
	elif m.k == "rel":
		joy.held = false
		joy.value = Vector2.ZERO
		if mode == "roll" and stamina < 0.95:
			act()
	elif waits[turn] == 0:
		set_mode("flick")
		dir = Vector3(m.d[0], 0, m.d[1]).normalized()
		angle.value = m.a
		power = clampf(m.pw, 0, 1)
		charging = true
		shoot()

func snapshot() -> Dictionary:
	var list = []
	for e in erasers:
		var q = e.quaternion
		list.append([e.position.x, e.position.y, e.position.z, q.x, q.y, q.z, q.w])
	return {"k": "s", "rd": rd, "g": game, "t": turn, "st": state, "md": mode, "sm": stamina, "pw": power,
		"d": [dir.x, dir.z], "sc": score, "life": life, "waits": waits, "e": list, "p": pop}

func apply(s: Dictionary):
	var fresh = int(s.rd) != rd
	if fresh:
		super.setup(s.g, 0)
		rd = int(s.rd)
		for e in erasers:
			e.freeze = true
	var new_turn = fresh or int(s.t) != turn
	var before = str([turn, state, life, waits])
	turn = int(s.t)
	state = s.st
	score = [int(s.sc[0]), int(s.sc[1])]
	life = s.life.map(func(x): return int(x))
	waits = s.waits.map(func(x): return int(x))
	targets = s.e
	if new_turn:
		charging = false
		power = 0.0
		joy.held = false
		joy.value = Vector2.ZERO
		joy.color = cols[turn]
		joy.queue_redraw()
		ring.material_override = mat(cols[turn], true)
		dir = Vector3(s.d[0], 0, s.d[1])
		set_mode("roll")
	if not mine() or state != "aim":
		set_mode(s.md)
		power = s.pw
		dir = Vector3(s.d[0], 0, s.d[1])
	stamina = s.sm
	for i in erasers.size():
		erasers[i].visible = life[i] > 0
	update_buttons()
	if new_turn or before != str([turn, state, life, waits]):
		draw_hud()
	if s.p == null:
		end_box.hide()
	elif int(s.p.n) != shown:
		shown = int(s.p.n)
		var n = shown
		var keep = state
		popup(s.p.t, s.p.b, func(): msg_out({"k": "ok", "n": n}))
		state = keep

func _physics_process(delta):
	if role != "g":
		super(delta)
	else:
		for i in mini(targets.size(), erasers.size()):
			var a = targets[i]
			var goal = Transform3D(Basis(Quaternion(a[3], a[4], a[5], a[6]).normalized()), Vector3(a[0], a[1], a[2]))
			erasers[i].global_transform = erasers[i].global_transform.interpolate_with(goal, minf(1.0, delta * 18.0))
	send_t += delta
	if role == "" or not started or send_t < 0.066:
		return
	send_t = 0.0
	if role == "h":
		msg_out(snapshot())
	elif mine() and state == "aim":
		msg_out({"k": "in", "md": mode, "j": [joy.value.x, joy.value.y], "h": joy.held, "d": [dir.x, dir.z]})

func _process(delta):
	if ws:
		ws.poll()
		var st = ws.get_ready_state()
		if st == WebSocketPeer.STATE_OPEN:
			if not hello.is_empty():
				msg_out(hello)
				hello = {}
			while ws and ws.get_available_packet_count() > 0:
				var m = JSON.parse_string(ws.get_packet().get_string_from_utf8())
				if m is Dictionary:
					receive(m)
		elif st == WebSocketPeer.STATE_CLOSED:
			fail("연결이 끊겼어")
	super(delta)
	if role != "":
		var size = get_viewport().get_visible_rect().size
		var d = maxf(24.0, 16.0 * size.y / size.x)
		var side = -1.0 if role == "g" else 1.0
		cam.position = Vector3(0, d * 0.8, side * d * 0.6)
		cam.look_at(Vector3.ZERO)
