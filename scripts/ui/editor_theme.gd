class_name EvaEditorTheme
extends RefCounted

const BG_DARK: Color = Color("#181c24")
const BG_PANEL: Color = Color("#212632")
const BG_CARD: Color = Color("#282f3e")
const BG_INPUT: Color = Color("#151921")
const BORDER_SUBTLE: Color = Color("#363f52")
const BORDER_ACCENT: Color = Color("#5b84b1")
const BORDER_SIM_ACTIVE: Color = Color("#f0b429")
const TEXT_PRIMARY: Color = Color("#e6eaf2")
const TEXT_MUTED: Color = Color("#98a3b8")
const TEXT_WARN: Color = Color("#f0a830")
const TEXT_ERROR: Color = Color("#e85d5d")
const TEXT_OK: Color = Color("#4fbf7f")

const PORT_COLOR_FLOW: Color = Color("#7db3e8")
const PORT_COLOR_CHOICE: Color = Color("#e6a84c")
const PORT_COLOR_BRANCH: Color = Color("#b882d6")


static func get_node_header_color(node_type: String) -> Color:
	match node_type:
		NodeDef.TYPE_START:
			return Color("#2d6a4f")
		NodeDef.TYPE_SPEECH:
			return Color("#2f4f7f")
		NodeDef.TYPE_CHOICE:
			return Color("#8a5a1e")
		NodeDef.TYPE_BRANCH:
			return Color("#643b78")
		NodeDef.TYPE_SET_VAR:
			return Color("#246b73")
		NodeDef.TYPE_COMMAND:
			return Color("#8c3f32")
		NodeDef.TYPE_END:
			return Color("#7a2e3a")
		_:
			return Color("#3a4252")


static func get_node_type_label(node_type: String) -> String:
	match node_type:
		NodeDef.TYPE_START:
			return "START"
		NodeDef.TYPE_SPEECH:
			return "SPEECH"
		NodeDef.TYPE_CHOICE:
			return "CHOICE"
		NodeDef.TYPE_BRANCH:
			return "BRANCH"
		NodeDef.TYPE_SET_VAR:
			return "SET_VAR"
		NodeDef.TYPE_COMMAND:
			return "COMMAND"
		NodeDef.TYPE_END:
			return "END"
		_:
			return node_type


static func make_flat_box(
	bg: Color,
	border: Color = Color.TRANSPARENT,
	border_width: int = 1,
	radius: int = 4,
	pad_x: int = 8,
	pad_y: int = 5,
) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	if border != Color.TRANSPARENT and border_width > 0:
		sb.border_color = border
		sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = float(pad_x)
	sb.content_margin_right = float(pad_x)
	sb.content_margin_top = float(pad_y)
	sb.content_margin_bottom = float(pad_y)
	return sb


static func build_theme() -> Theme:
	var theme: Theme = Theme.new()
	theme.default_font_size = 14

	var panel_sb: StyleBoxFlat = make_flat_box(BG_PANEL, BORDER_SUBTLE, 1, 4, 8, 8)
	var btn_normal: StyleBoxFlat = make_flat_box(Color("#2c3444"), BORDER_SUBTLE, 1, 4, 10, 6)
	var btn_hover: StyleBoxFlat = make_flat_box(Color("#364156"), BORDER_ACCENT, 1, 4, 10, 6)
	var btn_pressed: StyleBoxFlat = make_flat_box(Color("#253247"), BORDER_ACCENT, 1, 4, 10, 6)
	var btn_disabled: StyleBoxFlat = make_flat_box(Color("#1f242e"), Color("#2c3342"), 1, 4, 10, 6)
	var input_sb: StyleBoxFlat = make_flat_box(BG_INPUT, BORDER_SUBTLE, 1, 4, 8, 5)
	var input_focus: StyleBoxFlat = make_flat_box(BG_INPUT, BORDER_ACCENT, 1, 4, 8, 5)

	theme.set_stylebox("panel", "PanelContainer", panel_sb)
	theme.set_stylebox("panel", "TabContainer", panel_sb)
	theme.set_stylebox("normal", "Button", btn_normal)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("disabled", "Button", btn_disabled)
	theme.set_stylebox("normal", "LineEdit", input_sb)
	theme.set_stylebox("focus", "LineEdit", input_focus)
	theme.set_stylebox("normal", "TextEdit", input_sb)
	theme.set_stylebox("focus", "TextEdit", input_focus)
	theme.set_stylebox("panel", "ItemList", input_sb)

	theme.set_color("font_color", "Label", TEXT_PRIMARY)
	theme.set_color("font_color", "Button", TEXT_PRIMARY)
	theme.set_color("font_hover_color", "Button", Color("#ffffff"))
	theme.set_color("font_pressed_color", "Button", Color("#ffffff"))
	theme.set_color("font_disabled_color", "Button", TEXT_MUTED)
	theme.set_color("font_color", "LineEdit", TEXT_PRIMARY)
	theme.set_color("font_color", "TextEdit", TEXT_PRIMARY)
	theme.set_color("font_color", "ItemList", TEXT_PRIMARY)

	return theme
