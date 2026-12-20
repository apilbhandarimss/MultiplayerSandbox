extends CharacterBody3D

const SPEED = 5.0
const JUMP_VELOCITY = 4.5

@export var mouse_sensitivity: float = 0.003
@export var turn_speed: float = 10.0
## Drag your instanced blocky_01_hero node here. If left empty, it's found automatically.
@export var visuals: Node3D

@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D

var animation_player: AnimationPlayer
var walk_animation: StringName = ""
var idle_animation: StringName = ""


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	spring_arm.add_excluded_object(get_rid())

	# Find the model: first Node3D child that isn't the camera rig or collision
	if visuals == null:
		for child in get_children():
			if child is Node3D and not (child is CollisionShape3D) and child != camera_pivot:
				visuals = child
				break
	if visuals == null:
		push_error("No model node found. Insta
nce blocky_01_hero.glb as a child of this body.")
		return
	print("Using model node: ", visuals.name)

	# Find the AnimationPlayer anywhere under the model
	var found := visuals.find_children("*", "AnimationPlayer", true, false)
	if found.is_empty():
		push_warning("blocky_01_hero.glb has no AnimationPlayer. It will move but not animate.")
		return
	animation_player = found[0]

	var animations := animation_player.get_animation_list()
	print("Available animations: ", animations)

	for anim in animations:
		var n := String(anim).to_lower()
		if walk_animation == "" and ("walk" in n or "run" in n):
			walk_animation = anim
		if idle_animation == "" and "idle" in n:
			idle_animation = anim
	if walk_animation == "" and not animations.is_empty():
		# skip the default "RESET" track if present
		for anim in animations:
			if anim != &"RESET":
				walk_animation = anim
				break

	if walk_animation != "":
		animation_player.get_animation(walk_animation).loop_mode = Animation.LOOP_LINEAR
	if idle_animation != "":
		animation_player.get_animation(idle_animation).loop_mode = Animation.LOOP_LINEAR


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		camera_pivot.rotation.y -= event.screen_relative.x * mouse_sensitivity
		spring_arm.rotation.x -= event.screen_relative.y * mouse_sensitivity
		spring_arm.rotation.x = clampf(spring_arm.rotation.x, deg_to_rad(-60), deg_to_rad(30))

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if event is InputEventMouseButton and event.pressed \
			and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta

	if Input.is_action_just_pressed("ui_accept") and is_on_floor():
		velocity.y = JUMP_VELOCITY

	var input_dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var cam_basis := Basis(Vector3.UP, camera_pivot.rotation.y)
	var direction := (cam_basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	if direction:
		velocity.x = direction.x * SPEED
		velocity.z = direction.z * SPEED

		if visuals:
			var target_yaw := atan2(direction.x, direction.z)
			visuals.rotation.y = lerp_angle(visuals.rotation.y, target_yaw, turn_speed * delta)

		_play(walk_animation)
	else:
		velocity.x = move_toward(velocity.x, 0, SPEED)
		velocity.z = move_toward(velocity.z, 0, SPEED)

		if idle_animation != "":
			_play(idle_animation)
		elif animation_player and animation_player.is_playing():
			animation_player.stop()

	move_and_slide()


func _play(anim: StringName) -> void:
	if animation_player and anim != "" and animation_player.current_animation != anim:
		animation_player.play(anim, 0.15)
