extends Control
## ノベルゲームの本体。
## 画面はすべてこのスクリプトが組み立てるので、シナリオと素材を差し替えるだけで動きます。

const Parser := preload("res://scripts/scenario_parser.gd")

const SCENARIO_DIR := "res://scenario/"
const BG_DIR := "res://assets/bg/"
const CHARA_DIR := "res://assets/chara/"
const BGM_DIR := "res://assets/bgm/"
const SE_DIR := "res://assets/se/"
const FONT_DIR := "res://assets/fonts/"
const SETTINGS_PATH := "res://settings.cfg"

const IMAGE_EXTS := ["png", "jpg", "jpeg", "webp"]
const AUDIO_EXTS := ["ogg", "mp3", "wav"]
const FONT_EXTS := ["otf", "ttf", "woff2", "woff"]

const SAVE_SLOTS := 3
const SCREEN := Vector2(1280, 720)
const POSITIONS := {"left": 0.22, "center": 0.5, "right": 0.78}
const CHARA_HEIGHT_RATIO := 0.95  # 立ち絵の高さ（画面の高さに対する割合）
const FADE_TIME := 0.4

var settings := {
	"title": "ノベルゲーム",
	"start": "main",
	"text_speed": 40,
	"font_size": 26,
}

# 読み込んだシナリオ（ファイル名 -> 解析結果）
var _scenarios := {}
var _errors_shown := {}

# ---- ゲームの状態（セーブ対象） ----
var _file := ""           # 今のシナリオファイル名
var _index := 0           # 次に実行する命令の番号
var _shown_index := 0     # 今画面に出ているセリフ／選択肢の命令番号
var _bg := ""
var _charas := {}         # キャラ名 -> {"expr": 表情, "pos": 位置}
var _bgm := ""
var _vars := {}           # 記録（@set / @add で変わる値）

# ---- 進行の状態 ----
var _running := false
var _typing := false
var _waiting := false
var _ended := false
var _gen := 0             # リセットのたびに増やす（待機中の処理を無効にするため）
var _pending_errors: Array = []

# ---- 画面部品 ----
var _bg_back: TextureRect
var _bg_front: TextureRect
var _bg_tween: Tween
var _chara_layer: Control
var _chara_nodes := {}
var _msg_panel: PanelContainer
var _name_label: Label
var _text_label: Label
var _text_tween: Tween
var _choice_area: CenterContainer
var _choice_box: VBoxContainer
var _menu_bar: HBoxContainer
var _slot_panel: Control
var _slot_title: Label
var _slot_list: VBoxContainer
var _slot_mode := "save"
var _title_screen: Control
var _title_bg: TextureRect
var _continue_button: Button
var _bgm_player: AudioStreamPlayer
var _se_player: AudioStreamPlayer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_settings()
	_setup_theme()
	_build_ui()
	_show_title()


# =====================================================================
# 設定・見た目
# =====================================================================

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	for key in settings.keys():
		settings[key] = cfg.get_value("game", key, settings[key])


func _setup_theme() -> void:
	var t := Theme.new()
	t.default_font_size = int(settings["font_size"])
	var font_path := _find_file(FONT_DIR, "main", FONT_EXTS)
	if font_path != "":
		t.default_font = load(font_path)
	theme = t


func _build_ui() -> void:
	# 一番下の黒
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(black)
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# 背景（切り替え時に重ねてフェードするため2枚）
	_bg_back = _make_bg_rect()
	_bg_front = _make_bg_rect()

	# 立ち絵
	_chara_layer = Control.new()
	_chara_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_chara_layer)
	_chara_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# メッセージウィンドウ
	_msg_panel = PanelContainer.new()
	_msg_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.72)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(20)
	_msg_panel.add_theme_stylebox_override("panel", sb)
	add_child(_msg_panel)
	_msg_panel.position = Vector2(40, SCREEN.y - 220)
	_msg_panel.size = Vector2(SCREEN.x - 80, 196)

	var msg_box := VBoxContainer.new()
	msg_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	msg_box.add_theme_constant_override("separation", 6)
	_msg_panel.add_child(msg_box)

	_name_label = Label.new()
	_name_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	_name_label.custom_minimum_size = Vector2(0, int(settings["font_size"]) + 8)
	msg_box.add_child(_name_label)

	_text_label = Label.new()
	_text_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_text_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	msg_box.add_child(_text_label)

	# クリックを受け取る透明な板（メッセージより上、ボタンより下）
	var catcher := Control.new()
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(catcher)
	catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	catcher.gui_input.connect(_on_screen_input)

	# 選択肢
	_choice_area = CenterContainer.new()
	_choice_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_choice_area)
	_choice_area.position = Vector2.ZERO
	_choice_area.size = Vector2(SCREEN.x, SCREEN.y - 230)
	_choice_box = VBoxContainer.new()
	_choice_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choice_box.add_theme_constant_override("separation", 16)
	_choice_area.add_child(_choice_box)
	_choice_area.visible = false

	# 右上のメニュー
	_menu_bar = HBoxContainer.new()
	_menu_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_bar.add_theme_constant_override("separation", 8)
	add_child(_menu_bar)
	_menu_bar.add_child(_make_button("セーブ", func(): _open_slots("save"), Vector2(110, 44)))
	_menu_bar.add_child(_make_button("ロード", func(): _open_slots("load"), Vector2(110, 44)))
	_menu_bar.add_child(_make_button("タイトル", _show_title, Vector2(110, 44)))
	_menu_bar.position = Vector2(SCREEN.x - 3 * 110 - 2 * 8 - 16, 16)

	# タイトル画面（その上にセーブ／ロード画面を重ねる）
	_build_title_screen()
	_build_slot_panel()

	# 音
	_bgm_player = AudioStreamPlayer.new()
	add_child(_bgm_player)
	_bgm_player.finished.connect(_on_bgm_finished)
	_se_player = AudioStreamPlayer.new()
	add_child(_se_player)


func _make_bg_rect() -> TextureRect:
	var r := TextureRect.new()
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return r


func _make_button(text: String, callback: Callable, min_size := Vector2(320, 56)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(callback)
	return b


func _build_slot_panel() -> void:
	_slot_panel = Control.new()
	_slot_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_slot_panel)
	_slot_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slot_panel.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slot_panel.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.12, 0.16, 0.95)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)

	_slot_title = Label.new()
	_slot_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_slot_title.add_theme_font_size_override("font_size", 34)
	box.add_child(_slot_title)

	_slot_list = VBoxContainer.new()
	_slot_list.add_theme_constant_override("separation", 10)
	box.add_child(_slot_list)

	box.add_child(_make_button("閉じる", func(): _slot_panel.visible = false))
	_slot_panel.visible = false


func _build_title_screen() -> void:
	_title_screen = Control.new()
	_title_screen.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_title_screen)
	_title_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.08, 0.12)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_screen.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# assets/bg/title.png があればタイトル画面の背景に使う
	_title_bg = TextureRect.new()
	_title_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_title_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_title_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_screen.add_child(_title_bg)
	_title_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var title_img := _find_file(BG_DIR, "title", IMAGE_EXTS)
	if title_img != "":
		_title_bg.texture = load(title_img)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_screen.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	center.add_child(box)

	var title := Label.new()
	title.text = str(settings["title"])
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 60)
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 8)
	box.add_child(title)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 40)
	box.add_child(spacer)

	box.add_child(_make_button("はじめから", _start_new))
	_continue_button = _make_button("つづきから", func(): _open_slots("load"))
	box.add_child(_continue_button)


# =====================================================================
# 画面遷移
# =====================================================================

func _show_title() -> void:
	_reset_state()
	_running = false
	_slot_panel.visible = false
	_menu_bar.visible = false
	_title_screen.visible = true
	var has_save := false
	for slot in range(1, SAVE_SLOTS + 1):
		if not _read_save(slot).is_empty():
			has_save = true
	_continue_button.disabled = not has_save


func _start_new() -> void:
	_reset_state()
	_title_screen.visible = false
	_menu_bar.visible = true
	_running = true
	if _enter_file(str(settings["start"]), ""):
		_step()


func _reset_state() -> void:
	_gen += 1
	if _text_tween and _text_tween.is_valid():
		_text_tween.kill()
	if _bg_tween and _bg_tween.is_valid():
		_bg_tween.kill()
	for node in _chara_nodes.values():
		node.queue_free()
	_chara_nodes.clear()
	_charas.clear()
	_bg = ""
	_bg_back.texture = null
	_bg_front.texture = null
	_bg_front.modulate.a = 1.0
	_bgm = ""
	_bgm_player.stop()
	_vars.clear()
	_clear_choices()
	_name_label.text = ""
	_text_label.text = ""
	_file = ""
	_index = 0
	_shown_index = 0
	_typing = false
	_waiting = false
	_ended = false
	_pending_errors.clear()
	_errors_shown.clear()


# =====================================================================
# 入力
# =====================================================================

func _on_screen_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_advance()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept") and not event.is_echo():
		_advance()
		get_viewport().set_input_as_handled()


func _advance() -> void:
	if not _running or _title_screen.visible or _slot_panel.visible:
		return
	if _typing:
		_finish_typing()
	elif _waiting:
		_waiting = false
		if _ended:
			_show_title()
		else:
			_step()


# =====================================================================
# シナリオの実行
# =====================================================================

## シナリオファイルに入る。label が空なら先頭から。
func _enter_file(file: String, label: String) -> bool:
	file = file.trim_suffix(".txt")
	var data := _get_scenario(file)
	if data.is_empty():
		_show_error("シナリオが見つかりません: scenario/%s.txt" % file)
		return false
	_file = file
	_index = 0
	if not _errors_shown.has(file):
		_errors_shown[file] = true
		_pending_errors.append_array(data["errors"])
	if label != "":
		if data["labels"].has(label):
			_index = data["labels"][label]
		else:
			_pending_errors.append("ラベル *%s が %s.txt にありません" % [label, file])
	return true


func _get_scenario(file: String) -> Dictionary:
	if _scenarios.has(file):
		return _scenarios[file]
	var path := SCENARIO_DIR + file + ".txt"
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed := Parser.parse(text, file + ".txt")
	_scenarios[file] = parsed
	return parsed


## 次に止まる場所（セリフ・選択肢・待ち・終わり）まで命令を実行する
func _step() -> void:
	var gen := _gen
	while true:
		if not _pending_errors.is_empty():
			_show_error(str(_pending_errors.pop_front()))
			return

		if not _scenarios.has(_file):
			_show_end()
			return
		var commands: Array = _scenarios[_file]["commands"]
		if _index >= commands.size():
			_show_end()
			return

		var c: Dictionary = commands[_index]
		_index += 1
		var err := ""

		match c["type"]:
			"say":
				_shown_index = _index - 1
				_show_text(c["name"], c["text"])
				return
			"choice":
				_shown_index = _index - 1
				_show_choice(c["options"])
				return
			"bg":
				err = _set_bg(c["file"], FADE_TIME)
			"show":
				err = _show_chara(c["chara"], c["expr"], c["pos"], FADE_TIME)
			"hide":
				err = _hide_chara(c["chara"], FADE_TIME)
			"bgm":
				err = _play_bgm(c["file"])
			"se":
				err = _play_se(c["file"])
			"wait":
				await get_tree().create_timer(c["sec"]).timeout
				if gen != _gen:
					return
			"jump":
				_index = _scenarios[_file]["labels"].get(c["label"], _index)
			"set":
				_vars[c["name"]] = c["value"]
			"add":
				_vars[c["name"]] = int(_vars.get(c["name"], 0)) + int(c["value"])
			"if_jump":
				if _check(c["cond"]):
					_index = _scenarios[_file]["labels"].get(c["label"], _index)
			"unless_jump":
				if not _check(c["cond"]):
					_index = _scenarios[_file]["labels"].get(c["label"], _index)
			"next":
				if not _enter_file(c["target"], c["label"]):
					return
			"end":
				_shown_index = _index - 1
				_show_end()
				return

		if err != "":
			_show_error("%s（%s %d行目）" % [err, c["file"], c["line"]])
			return


## @if の条件を今の記録で判定する
func _check(cond: Dictionary) -> bool:
	var v := int(_vars.get(cond["name"], 0))
	var n := int(cond["value"])
	match cond["op"]:
		"==": return v == n
		"!=": return v != n
		">=": return v >= n
		"<=": return v <= n
		">": return v > n
		"<": return v < n
	return false


func _show_end() -> void:
	_ended = true
	_name_label.text = ""
	_text_label.text = "― おわり ―　（クリックでタイトルへ）"
	_text_label.visible_ratio = 1.0
	_typing = false
	_waiting = true


func _show_error(message: String) -> void:
	_name_label.text = "エラー"
	_text_label.text = message
	_text_label.visible_ratio = 1.0
	_typing = false
	_waiting = true
	push_warning(message)


# ---- 文章 ----

func _show_text(speaker: String, text: String) -> void:
	_name_label.text = speaker
	_text_label.text = text
	_waiting = false
	if _text_tween and _text_tween.is_valid():
		_text_tween.kill()
	var speed := float(settings["text_speed"])
	if speed <= 0.0:
		_finish_typing()
		return
	_typing = true
	_text_label.visible_ratio = 0.0
	_text_tween = create_tween()
	_text_tween.tween_property(_text_label, "visible_ratio", 1.0, text.length() / speed)
	_text_tween.finished.connect(_finish_typing)


func _finish_typing() -> void:
	if _text_tween and _text_tween.is_valid():
		_text_tween.kill()
	_text_label.visible_ratio = 1.0
	_typing = false
	_waiting = true


# ---- 選択肢 ----

func _show_choice(options: Array) -> void:
	_clear_choices()
	_waiting = false
	_typing = false
	for opt in options:
		var b := _make_button(opt["text"], _on_choice.bind(opt["label"]), Vector2(640, 60))
		_choice_box.add_child(b)
	_choice_area.visible = true


func _on_choice(label: String) -> void:
	_clear_choices()
	_index = _scenarios[_file]["labels"].get(label, _index)
	_step()


func _clear_choices() -> void:
	for child in _choice_box.get_children():
		child.queue_free()
	_choice_area.visible = false


# ---- 背景 ----

func _set_bg(file: String, fade: float) -> String:
	if _bg_tween and _bg_tween.is_valid():
		_bg_tween.kill()
	# 今見えている背景を後ろに回す
	_bg_back.texture = _bg_front.texture if _bg_front.modulate.a > 0.01 else null

	if file == "none":
		_bg = ""
		_bg_front.texture = null
		return ""

	var path := _find_file(BG_DIR, file, IMAGE_EXTS)
	if path == "":
		return "背景画像が見つかりません: assets/bg/" + file
	_bg = file
	_bg_front.texture = load(path)
	if fade > 0.0:
		_bg_front.modulate.a = 0.0
		_bg_tween = create_tween()
		_bg_tween.tween_property(_bg_front, "modulate:a", 1.0, fade)
	else:
		_bg_front.modulate.a = 1.0
	return ""


# ---- 立ち絵 ----

func _show_chara(chara: String, expr: String, pos: String, fade: float) -> String:
	var path := _find_file(CHARA_DIR + chara + "/", expr, IMAGE_EXTS)
	if path == "":
		return "立ち絵が見つかりません: assets/chara/%s/%s" % [chara, expr]
	if pos == "":
		pos = _charas[chara]["pos"] if _charas.has(chara) else "center"
	var tex: Texture2D = load(path)

	var rect: TextureRect
	var is_new := not _chara_nodes.has(chara)
	if is_new:
		rect = TextureRect.new()
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chara_layer.add_child(rect)
		_chara_nodes[chara] = rect
	else:
		rect = _chara_nodes[chara]

	rect.texture = tex
	var h := SCREEN.y * CHARA_HEIGHT_RATIO
	var w := h * tex.get_width() / float(tex.get_height())
	rect.size = Vector2(w, h)
	rect.position = Vector2(SCREEN.x * POSITIONS[pos] - w / 2.0, SCREEN.y - h)
	_charas[chara] = {"expr": expr, "pos": pos}

	if is_new and fade > 0.0:
		rect.modulate.a = 0.0
		create_tween().tween_property(rect, "modulate:a", 1.0, fade)
	return ""


func _hide_chara(chara: String, fade: float) -> String:
	var targets: Array = _chara_nodes.keys() if chara == "all" else [chara]
	if chara != "all" and not _chara_nodes.has(chara):
		return "表示されていないキャラを消そうとしました: " + chara
	for key in targets:
		var rect: TextureRect = _chara_nodes[key]
		_chara_nodes.erase(key)
		_charas.erase(key)
		if fade > 0.0:
			var tw := create_tween()
			tw.tween_property(rect, "modulate:a", 0.0, fade)
			tw.tween_callback(rect.queue_free)
		else:
			rect.queue_free()
	return ""


# ---- 音 ----

func _play_bgm(file: String) -> String:
	if file == "stop":
		_bgm = ""
		_bgm_player.stop()
		return ""
	if file == _bgm and _bgm_player.playing:
		return ""
	var path := _find_file(BGM_DIR, file, AUDIO_EXTS)
	if path == "":
		return "BGMが見つかりません: assets/bgm/" + file
	_bgm = file
	_bgm_player.stream = load(path)
	_bgm_player.play()
	return ""


func _on_bgm_finished() -> void:
	# ループ再生
	if _bgm != "":
		_bgm_player.play()


func _play_se(file: String) -> String:
	var path := _find_file(SE_DIR, file, AUDIO_EXTS)
	if path == "":
		return "効果音が見つかりません: assets/se/" + file
	_se_player.stream = load(path)
	_se_player.play()
	return ""


# =====================================================================
# セーブ／ロード
# =====================================================================

func _save_path(slot: int) -> String:
	return "user://save_%d.json" % slot


func _read_save(slot: int) -> Dictionary:
	if not FileAccess.file_exists(_save_path(slot)):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(_save_path(slot)))
	return parsed if parsed is Dictionary else {}


func _open_slots(mode: String) -> void:
	_slot_mode = mode
	_slot_title.text = "セーブ" if mode == "save" else "ロード"
	for child in _slot_list.get_children():
		child.queue_free()
	for slot in range(1, SAVE_SLOTS + 1):
		var data := _read_save(slot)
		var label := "スロット%d　" % slot
		if data.is_empty():
			label += "（空き）"
		else:
			label += "%s　%s" % [data.get("time", ""), data.get("text", "")]
		var b := _make_button(label, _on_slot_pressed.bind(slot), Vector2(760, 64))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.disabled = mode == "load" and data.is_empty()
		_slot_list.add_child(b)
	_slot_panel.visible = true


func _on_slot_pressed(slot: int) -> void:
	if _slot_mode == "save":
		_save_game(slot)
		_slot_panel.visible = false
	else:
		_load_game(slot)


func _save_game(slot: int) -> void:
	var snippet := _text_label.text.replace("\n", " ")
	if snippet.length() > 24:
		snippet = snippet.left(24) + "…"
	var data := {
		"file": _file,
		"index": _shown_index,
		"bg": _bg,
		"charas": _charas,
		"bgm": _bgm,
		"vars": _vars,
		"text": snippet,
		"time": Time.get_datetime_string_from_system(false, true),
	}
	var f := FileAccess.open(_save_path(slot), FileAccess.WRITE)
	if f == null:
		_show_error("セーブできませんでした")
		return
	f.store_string(JSON.stringify(data))
	f.close()


func _load_game(slot: int) -> void:
	var data := _read_save(slot)
	if data.is_empty():
		return
	_reset_state()
	_slot_panel.visible = false
	_title_screen.visible = false
	_menu_bar.visible = true
	_running = true
	if not _enter_file(str(data.get("file", "")), ""):
		return
	_index = int(data.get("index", 0))
	var saved_vars = data.get("vars", {})
	if saved_vars is Dictionary:
		for key in saved_vars:
			_vars[key] = int(saved_vars[key])
	var bg := str(data.get("bg", ""))
	if bg != "":
		_set_bg(bg, 0.0)
	var charas: Dictionary = data.get("charas", {})
	for chara in charas:
		_show_chara(chara, str(charas[chara]["expr"]), str(charas[chara]["pos"]), 0.0)
	var bgm := str(data.get("bgm", ""))
	if bgm != "":
		_play_bgm(bgm)
	_step()


# =====================================================================
# 補助
# =====================================================================

## dir の中から base という名前のファイルを探す。拡張子を省略した場合は exts の順に試す。
func _find_file(dir: String, base: String, exts: Array) -> String:
	if base.get_extension() != "":
		var p := dir + base
		return p if ResourceLoader.exists(p) else ""
	for ext in exts:
		var p2: String = dir + base + "." + ext
		if ResourceLoader.exists(p2):
			return p2
	return ""
