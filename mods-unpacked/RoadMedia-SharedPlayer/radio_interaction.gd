extends Node

const RadioController := preload("radio_controller.gd")

var open_browser := Callable()
var is_blocked := Callable()
var _hint: Label
var _next_update := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var layer := CanvasLayer.new()
	layer.layer = 110
	add_child(layer)
	_hint = Label.new()
	_hint.name = "RadioInteractionHint"
	_hint.text = "[J] Open internet radio"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_preset(Control.PRESET_CENTER)
	_hint.offset_left = -160
	_hint.offset_right = 160
	_hint.offset_top = 82
	_hint.offset_bottom = 110
	_hint.add_theme_color_override("font_color", Color.WHITE)
	_hint.add_theme_color_override("font_outline_color", Color.BLACK)
	_hint.add_theme_constant_override("outline_size", 4)
	_hint.hide()
	layer.add_child(_hint)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now < _next_update:
		return
	_next_update = now + 100
	_hint.visible = _can_open()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not key or not key.pressed or key.echo or key.physical_keycode != KEY_J \
			or key.ctrl_pressed or key.shift_pressed or key.alt_pressed or key.meta_pressed:
		return
	if not _can_open() or not open_browser.is_valid():
		return
	get_viewport().set_input_as_handled()
	open_browser.call()
	_hint.hide()


func _can_open() -> bool:
	if is_blocked.is_valid() and bool(is_blocked.call()):
		return false
	var core := get_node_or_null("/root/Core")
	if core and core.has_method("mouse_should_be_captured"):
		if not bool(core.call("mouse_should_be_captured")):
			return false
	elif Input.mouse_mode == Input.MOUSE_MODE_VISIBLE or Input.mouse_mode == Input.MOUSE_MODE_CONFINED:
		return false
	for player in get_tree().get_nodes_in_group("player"):
		var interactor := player.get_node_or_null("Interactor")
		if not interactor or not interactor.can_process():
			continue
		var target: Variant = interactor.get("target")
		if target is Node and is_instance_valid(target) and _radio_for_target(target):
			return true
	return false


static func _radio_for_target(target: Node) -> Node:
	var parent := target
	while is_instance_valid(parent) and parent.get_parent():
		if _is_radio(parent):
			return parent
		var radio := parent.get_node_or_null("RadioSound")
		if radio and _is_radio(radio) and _target_on_mount(target, radio):
			return radio
		parent = parent.get_parent()
	return null


static func _is_radio(node: Node) -> bool:
	var script: Variant = node.get_script()
	return script is Script and script.resource_path == RadioController.RADIO_SCRIPT


static func _target_on_mount(target: Node, radio: Node) -> bool:
	var mount: Variant = radio.get("mount")
	if not mount is Node or not is_instance_valid(mount):
		return false
	if target == mount or mount.is_ancestor_of(target):
		return true
	var look: Variant = mount.get("_look")
	return look is Node and is_instance_valid(look) and (target == look or look.is_ancestor_of(target))
