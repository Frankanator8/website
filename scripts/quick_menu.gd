extends CanvasLayer

# Bottom-right "Quick Travel" menu. It reads the TeleportPoints living under
# `quicks` and paints them as a collapsible tree, using each point's
# quick_menu_parent export to work out the nesting. Clicking a row warps the
# player straight to that point.

@export var quicks: Node
@export var player: Node2D

const MARGIN := 24.0
const INDENT := 18.0
const TITLE := "QUICK TRAVEL"
const FONT_PATH := "res://assets/font/Jersey25-Regular.ttf"

var _font: Font
var _menu: PanelContainer
var _list: VBoxContainer
var _collapse_button: Button

var _points: Array[Node] = []
var _parent_of: Dictionary = {}   # point -> parent point (or null)
var _children_of: Dictionary = {} # point -> [direct children]

func _ready() -> void:
	if player == null:
		player = get_tree().get_first_node_in_group("player") as Node2D
	if quicks == null:
		quicks = get_tree().current_scene.get_node_or_null("Quicks")
	_font = load(FONT_PATH) as Font
	_collect()
	_build_menu()
	# Portrait phones turn the camera 90 degrees so the world stays landscape.
	# A plain CanvasLayer ignores that, so this menu has to turn with it.
	get_viewport().size_changed.connect(_match_screen)
	_match_screen()
	# Font metrics can settle a frame late on web; re-pin the panel once.
	await get_tree().process_frame
	if is_instance_valid(_menu):
		_pin_bottom_right()

func _quicks() -> Array[Node]:
	var out: Array[Node] = []
	if quicks == null:
		return out
	for child in quicks.get_children():
		if child is Node2D and child.has_method("reveal"):
			out.append(child)
	return out

func _collect() -> void:
	_points.clear()
	_parent_of.clear()
	_children_of.clear()
	_points = _quicks()
	for point in _points:
		_children_of[point] = []
	for point in _points:
		var parent := _resolve_parent(point)
		_parent_of[point] = parent
		if parent != null and _children_of.has(parent):
			_children_of[parent].append(point)

func _resolve_parent(point: Node) -> Node:
	var path: NodePath = point.get("quick_menu_parent") as NodePath
	if path == null or path.is_empty():
		return null
	return point.get_node_or_null(path) as Node

func _roots() -> Array[Node]:
	var roots: Array[Node] = []
	for point in _points:
		var parent: Node = _parent_of[point]
		if parent == null or not _points.has(parent):
			roots.append(point)
	return roots

func _build_menu() -> void:
	_menu = PanelContainer.new()
	_menu.name = "Menu"
	_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu.add_theme_stylebox_override("panel", _make_panel_style())
	add_child(_menu)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	_menu.add_child(outer)

	var header := HBoxContainer.new()
	outer.add_child(header)

	var title := Label.new()
	title.text = TITLE
	title.add_theme_font_override("font", _font)
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0, 0, 0, 1))
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	title.gui_input.connect(_on_header_pressed)
	header.add_child(title)

	_collapse_button = Button.new()
	_collapse_button.text = "+"
	_collapse_button.flat = true
	_collapse_button.toggle_mode = true
	_collapse_button.button_pressed = false
	_collapse_button.focus_mode = Control.FOCUS_NONE
	_collapse_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_collapse_button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_collapse_button.add_theme_font_override("font", _font)
	_collapse_button.add_theme_font_size_override("font_size", 22)
	_style_button(_collapse_button)
	_collapse_button.toggled.connect(_on_list_toggled)
	header.add_child(_collapse_button)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 4)
	_list.visible = false
	outer.add_child(_list)

	for point in _roots():
		_add_point(point, 0, _list)

	_pin_bottom_right()

func _add_point(point: Node, depth: int, into: VBoxContainer) -> void:
	var children: Array = _children_of[point]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	var indent := Control.new()
	indent.custom_minimum_size = Vector2(INDENT * depth, 0)
	indent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(indent)

	var has_children: bool = not children.is_empty()
	var toggle: Button = null
	if has_children:
		toggle = Button.new()
		toggle.text = "▾"
		toggle.flat = true
		toggle.toggle_mode = true
		toggle.button_pressed = true
		toggle.focus_mode = Control.FOCUS_NONE
		toggle.custom_minimum_size = Vector2(24, 0)
		toggle.add_theme_font_override("font", _font)
		toggle.add_theme_font_size_override("font_size", 18)
		_style_button(toggle)
		row.add_child(toggle)
	else:
		# Leaves have no toggle, so hold its width so rows line up.
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(24, 0)
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(gap)

	var label := str(point.get("point_name"))
	if label.is_empty():
		label = point.name

	var button := Button.new()
	button.text = label
	button.custom_minimum_size.x = 180.0
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_override("font", _font)
	button.add_theme_font_size_override("font_size", 20)
	button.pressed.connect(_teleport_to.bind(point))
	_style_button(button)
	row.add_child(button)

	into.add_child(row)

	if has_children:
		var children_box := VBoxContainer.new()
		children_box.add_theme_constant_override("separation", 4)
		into.add_child(children_box)
		toggle.toggled.connect(func(on: bool): children_box.visible = on)
		for child in children:
			_add_point(child, depth + 1, children_box)

func _teleport_to(point: Node) -> void:
	var goal := point as Node2D
	if player == null or not is_instance_valid(goal):
		return

	var place := func() -> void:
		player.global_position = goal.global_position
		if player.has_method("stop_moving"):
			player.stop_moving()

	var visual := player.get_node_or_null("Person") as Node2D
	if visual == null:
		place.call()
		return

	# Squash, hop, then spring back - same trick as the edge arrows.
	var visual_scale := visual.scale
	var tw := create_tween()
	tw.tween_property(visual, "scale", visual_scale * 0.3, 0.12)
	tw.tween_callback(place)
	tw.tween_property(visual, "scale", visual_scale, 0.2) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _on_list_toggled(on: bool) -> void:
	_list.visible = on
	_collapse_button.text = "–" if on else "+"

func _on_header_pressed(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_collapse_button.button_pressed = not _collapse_button.button_pressed

# Portrait phones turn the camera 90 degrees, so the layer rotates to follow and
# layout uses the swapped (landscape) axes.
func _layout_size() -> Vector2:
	var view := get_viewport().get_visible_rect().size
	if view.y > view.x:
		return Vector2(view.y, view.x)
	return view

func _match_screen() -> void:
	var view: Vector2 = get_viewport().get_visible_rect().size
	if view.y > view.x:
		transform = Transform2D(-PI / 2.0, Vector2(0.0, view.y))
	else:
		transform = Transform2D()
	if is_instance_valid(_menu):
		_pin_bottom_right()

func _pin_bottom_right() -> void:
	# Bottom-right corner of the gameplay area. Anchors sit at the viewport's
	# bottom-right, and GROW_BEGIN keeps that corner pinned as the panel resizes,
	# so an opened list grows up and left instead of off the bottom edge. Portrait
	# phones rotate the layer, so offsets are measured in the swapped layout space.
	_menu.anchor_left = 1.0
	_menu.anchor_top = 1.0
	_menu.anchor_right = 1.0
	_menu.anchor_bottom = 1.0
	_menu.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_menu.grow_vertical = Control.GROW_DIRECTION_BEGIN

	var view := get_viewport().get_visible_rect().size
	var layout := _layout_size()
	var size := _menu.get_combined_minimum_size()
	_menu.offset_right = layout.x - MARGIN - view.x
	_menu.offset_bottom = layout.y - MARGIN - view.y
	_menu.offset_left = _menu.offset_right - size.x
	_menu.offset_top = _menu.offset_bottom - size.y

func _make_panel_style() -> StyleBoxTexture:
	# Same light-blue box asset the dialogue/tooltip panels use.
	var sb := StyleBoxTexture.new()
	sb.texture = load("res://assets/dialogue.png") as Texture2D
	sb.texture_margin_left = 22.0
	sb.texture_margin_top = 22.0
	sb.texture_margin_right = 22.0
	sb.texture_margin_bottom = 22.0
	sb.content_margin_left = 30.0
	sb.content_margin_top = 26.0
	sb.content_margin_right = 30.0
	sb.content_margin_bottom = 30.0
	return sb

func _style_button(btn: Button) -> void:
	btn.add_theme_color_override("font_color", Color(0, 0, 0, 1))
	btn.add_theme_color_override("font_hover_color", Color("#3b82f6"))
	btn.add_theme_color_override("font_pressed_color", Color("#3b82f6"))
	btn.add_theme_color_override("font_focus_color", Color("#3b82f6"))

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(0.12, 0.2, 0.4, 0.1)
	hover.set_corner_radius_all(6)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(0.12, 0.2, 0.4, 0.18)
	pressed.set_corner_radius_all(6)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
