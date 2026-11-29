class_name EvaCsvUtil
extends RefCounted


static func parse_csv(raw_text: String) -> Array[PackedStringArray]:
	var text: String = raw_text
	if not text.is_empty() and text.unicode_at(0) == 0xFEFF:
		text = text.substr(1)

	var rows: Array[PackedStringArray] = []
	var current_row: Array[String] = []
	var field: String = ""
	var in_quotes: bool = false
	var i: int = 0
	var length: int = text.length()

	while i < length:
		var ch: String = text[i]
		if in_quotes:
			if ch == "\"":
				if i + 1 < length and text[i + 1] == "\"":
					field += "\""
					i += 2
					continue
				in_quotes = false
				i += 1
				continue
			field += ch
			i += 1
			continue

		if ch == "\"" and field.is_empty():
			in_quotes = true
			i += 1
			continue
		if ch == ",":
			current_row.append(field)
			field = ""
			i += 1
			continue
		if ch == "\r":
			if i + 1 < length and text[i + 1] == "\n":
				i += 1
			current_row.append(field)
			rows.append(PackedStringArray(current_row))
			current_row = []
			field = ""
			i += 1
			continue
		if ch == "\n":
			current_row.append(field)
			rows.append(PackedStringArray(current_row))
			current_row = []
			field = ""
			i += 1
			continue

		field += ch
		i += 1

	if not field.is_empty() or not current_row.is_empty():
		current_row.append(field)
		rows.append(PackedStringArray(current_row))

	return rows


static func escape_field(value: String) -> String:
	var needs_quotes: bool = (
		value.contains(",") or value.contains("\"") or value.contains("\n") or value.contains("\r")
	)
	if not needs_quotes:
		return value
	return "\"%s\"" % value.replace("\"", "\"\"")


static func format_row(fields: PackedStringArray) -> String:
	var parts: Array[String] = []
	for f: String in fields:
		parts.append(escape_field(f))
	return ",".join(PackedStringArray(parts))
