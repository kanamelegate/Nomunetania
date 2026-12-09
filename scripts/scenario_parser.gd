extends RefCounted
## シナリオ（.txt）を命令のリストに変換する。
## 書き方のルールは SCENARIO_GUIDE.md を参照。

const POS_ALIASES := {
	"left": "left", "center": "center", "right": "right",
	"左": "left", "中": "center", "中央": "center", "右": "right",
}


## 戻り値: {"commands": Array, "labels": Dictionary(ラベル名 -> 命令番号), "errors": Array}
static func parse(text: String, file_name: String) -> Dictionary:
	var commands: Array = []
	var labels: Dictionary = {}
	var errors: Array = []

	var say_re := RegEx.new()
	say_re.compile("^([^「」\\s]{1,20})「(.*)」$")

	# @if 〜 @else 〜 @endif の入れ子を追うためのスタック
	var if_stack: Array = []
	var if_count := 0

	var lines := text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
	var i := 0
	while i < lines.size():
		var line: String = lines[i].strip_edges()
		var line_no := i + 1
		i += 1

		if _is_blank_or_comment(line):
			continue

		var where := "（%s %d行目）" % [file_name, line_no]

		# ラベル  *名前
		if line.begins_with("*"):
			var label := line.substr(1).strip_edges()
			if label == "":
				errors.append("ラベル名が空です" + where)
			elif labels.has(label):
				errors.append("ラベル *%s が2回出てきます%s" % [label, where])
			else:
				labels[label] = commands.size()
			continue

		var c := {"line": line_no, "file": file_name}

		# 命令  @xxx
		if line.begins_with("@"):
			var parts := _split_args(line.substr(1))
			var cmd: String = String(parts[0]).to_lower() if parts.size() > 0 else ""
			var args: Array = parts.slice(1)

			# 条件分岐  @if 条件 -> ラベル ／ @if 条件 … @else … @endif
			if cmd == "if":
				var body_if := line.substr(1).strip_edges().substr(2).strip_edges()
				var arrow_if := body_if.rfind("->")
				var cond_text := body_if if arrow_if == -1 else body_if.substr(0, arrow_if)
				var cond = _parse_cond(cond_text)
				if cond is String:
					errors.append(cond + where)
					continue
				if arrow_if != -1:
					var target := body_if.substr(arrow_if + 2).strip_edges().trim_prefix("*")
					if target == "":
						errors.append("@if の -> のあとにラベル名が必要です" + where)
						continue
					c["type"] = "if_jump"
					c["cond"] = cond
					c["label"] = target
					commands.append(c)
				else:
					if_count += 1
					var block := {
						"else_label": "__if%d_else" % if_count,
						"end_label": "__if%d_end" % if_count,
						"has_else": false,
						"where": where,
					}
					if_stack.append(block)
					c["type"] = "unless_jump"
					c["cond"] = cond
					c["label"] = block["else_label"]
					commands.append(c)
				continue

			if cmd == "else":
				if if_stack.is_empty():
					errors.append("@else に対応する @if がありません" + where)
					continue
				var top: Dictionary = if_stack.back()
				if top["has_else"]:
					errors.append("ひとつの @if に @else が2回あります" + where)
					continue
				top["has_else"] = true
				c["type"] = "jump"
				c["label"] = top["end_label"]
				commands.append(c)
				labels[top["else_label"]] = commands.size()
				continue

			if cmd == "endif":
				if if_stack.is_empty():
					errors.append("@endif に対応する @if がありません" + where)
					continue
				var closing: Dictionary = if_stack.pop_back()
				if not closing["has_else"]:
					labels[closing["else_label"]] = commands.size()
				labels[closing["end_label"]] = commands.size()
				continue

			if cmd == "choice":
				# 続く「- 文 -> ラベル」の行を選択肢として読む
				var options: Array = []
				while i < lines.size():
					var opt_line: String = lines[i].strip_edges()
					if _is_blank_or_comment(opt_line):
						i += 1
						continue
					if not opt_line.begins_with("-"):
						break
					i += 1
					var opt_where := "（%s %d行目）" % [file_name, i]
					var body := opt_line.substr(1).strip_edges()
					var arrow := body.rfind("->")
					if arrow == -1:
						errors.append("選択肢は「- 表示する文 -> ラベル名」の形で書きます" + opt_where)
						continue
					var opt_text := body.substr(0, arrow).strip_edges()
					var opt_label := body.substr(arrow + 2).strip_edges().trim_prefix("*")
					if opt_text == "" or opt_label == "":
						errors.append("選択肢の文かラベル名が空です" + opt_where)
						continue
					options.append({"text": opt_text, "label": opt_label, "line": i})
				if options.is_empty():
					errors.append("@choice の下に「- 文 -> ラベル」の行がありません" + where)
				else:
					c["type"] = "choice"
					c["options"] = options
					commands.append(c)
				continue

			var err := _fill_command(cmd, args, c)
			if err != "":
				errors.append(err + where)
			else:
				commands.append(c)
			continue

		# セリフ  名前「セリフ」 / それ以外は地の文
		var m := say_re.search(line)
		c["type"] = "say"
		if m:
			c["name"] = m.get_string(1)
			c["text"] = "「" + m.get_string(2) + "」"
		else:
			c["name"] = ""
			c["text"] = line
		commands.append(c)

	for block in if_stack:
		errors.append("@if に対応する @endif がありません" + block["where"])

	# ジャンプ先・選択肢の行き先が存在するか確認
	for cmd_dict in commands:
		var targets: Array = []
		if cmd_dict["type"] in ["jump", "if_jump", "unless_jump"]:
			targets.append(cmd_dict["label"])
		elif cmd_dict["type"] == "choice":
			for opt in cmd_dict["options"]:
				targets.append(opt["label"])
		for t in targets:
			if not labels.has(t):
				errors.append("ラベル *%s が見つかりません（%s %d行目）" % [t, file_name, cmd_dict["line"]])

	return {"commands": commands, "labels": labels, "errors": errors}


## 命令ごとの引数を c に書き込む。問題があればエラー文を返す。
static func _fill_command(cmd: String, args: Array, c: Dictionary) -> String:
	match cmd:
		"bg":
			if args.size() < 1:
				return "@bg には画像名が必要です"
			c["type"] = "bg"
			c["file"] = args[0]
		"show":
			if args.size() < 2:
				return "@show は「@show キャラ名 表情 [位置]」の形で書きます"
			c["type"] = "show"
			c["chara"] = args[0]
			c["expr"] = args[1]
			c["pos"] = ""
			if args.size() >= 3:
				var pos: String = String(args[2]).to_lower()
				if not POS_ALIASES.has(pos):
					return "位置は left / center / right（左 / 中央 / 右）のどれかです: " + String(args[2])
				c["pos"] = POS_ALIASES[pos]
		"hide":
			c["type"] = "hide"
			c["chara"] = args[0] if args.size() >= 1 else "all"
		"bgm":
			if args.size() < 1:
				return "@bgm には曲名か stop が必要です"
			c["type"] = "bgm"
			c["file"] = args[0]
		"se":
			if args.size() < 1:
				return "@se には効果音名が必要です"
			c["type"] = "se"
			c["file"] = args[0]
		"wait":
			var sec := 1.0
			if args.size() >= 1:
				if not String(args[0]).is_valid_float():
					return "@wait の秒数は数字で書きます: " + String(args[0])
				sec = String(args[0]).to_float()
			c["type"] = "wait"
			c["sec"] = sec
		"jump":
			if args.size() < 1:
				return "@jump には行き先のラベル名が必要です"
			c["type"] = "jump"
			c["label"] = String(args[0]).trim_prefix("*")
		"next":
			if args.size() < 1:
				return "@next にはシナリオファイル名が必要です"
			c["type"] = "next"
			c["target"] = String(args[0]).trim_suffix(".txt")
			c["label"] = String(args[1]).trim_prefix("*") if args.size() >= 2 else ""
		"end":
			c["type"] = "end"
		"set":
			if args.size() < 1:
				return "@set には記録の名前が必要です"
			var set_value := 1
			if args.size() >= 2:
				if not String(args[1]).is_valid_int():
					return "@set の値は整数で書きます: " + String(args[1])
				set_value = String(args[1]).to_int()
			c["type"] = "set"
			c["name"] = args[0]
			c["value"] = set_value
		"add":
			if args.size() < 1:
				return "@add には記録の名前が必要です"
			var add_value := 1
			if args.size() >= 2:
				if not String(args[1]).is_valid_int():
					return "@add の数は整数で書きます: " + String(args[1])
				add_value = String(args[1]).to_int()
			c["type"] = "add"
			c["name"] = args[0]
			c["value"] = add_value
		_:
			return "知らない命令です: @" + cmd
	return ""


## 条件の文を {"name", "op", "value"} に変換する。書き方がおかしいときはエラー文（String）を返す。
## 書ける形:  名前 ／ !名前 ／ 名前 >= 2 （比較は == != >= <= > <）
static func _parse_cond(text: String) -> Variant:
	var t := text.replace("　", " ").strip_edges()
	if t == "":
		return "@if の条件が空です"
	if t.begins_with("!"):
		var neg_name := t.substr(1).strip_edges()
		if neg_name == "" or " " in neg_name:
			return "条件の書き方がおかしいです: " + text
		return {"name": neg_name, "op": "==", "value": 0}
	for op in [">=", "<=", "==", "!=", ">", "<"]:
		var pos := t.find(op)
		if pos != -1:
			var name_part := t.substr(0, pos).strip_edges()
			var value_part := t.substr(pos + op.length()).strip_edges()
			if name_part == "" or " " in name_part:
				return "条件の書き方がおかしいです: " + text
			if not value_part.is_valid_int():
				return "条件の数は整数で書きます: " + text
			return {"name": name_part, "op": op, "value": value_part.to_int()}
	if " " in t:
		return "条件の書き方がおかしいです: " + text
	return {"name": t, "op": "!=", "value": 0}


static func _is_blank_or_comment(line: String) -> bool:
	return line == "" or line.begins_with("#") or line.begins_with("//")


static func _split_args(s: String) -> Array:
	var normalized := s.replace("\t", " ").replace("　", " ")
	var result: Array = []
	for p in normalized.split(" ", false):
		result.append(p)
	return result
