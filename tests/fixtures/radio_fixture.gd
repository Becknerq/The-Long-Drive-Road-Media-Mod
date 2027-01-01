extends Node3D

var on := true
var volume := 10
var powered := true
var mount: Node3D
var _ch: AudioStreamPlayer3D
var _ch2: AudioStreamPlayer3D
var _static: AudioStreamPlayer3D


func _ready() -> void:
	_ch = AudioStreamPlayer3D.new()
	_ch2 = AudioStreamPlayer3D.new()
	_static = AudioStreamPlayer3D.new()
	add_child(_ch)
	add_child(_ch2)
	add_child(_static)


func _has_power() -> bool:
	return powered


func volume_gain(value: int) -> float:
	return float(value) / 10.0
