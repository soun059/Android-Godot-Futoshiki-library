extends CharacterBody2D

const SPEED = 250.0
const JUMP_VELOCITY = -370.0
const RESET_X = 3000.0
const START_POS = Vector2(115, -46)

@onready var sprite = $AnimatedSprite2D

var is_intro = true
var auto_run = false

func _ready():
	run_intro_sequence()

func run_intro_sequence():
	is_intro = true
	auto_run = false
	velocity = Vector2.ZERO
	global_position = START_POS

	sprite.flip_h = false
	sprite.play("Stand")
	await get_tree().create_timer(0.5).timeout

	sprite.flip_h = false
	await get_tree().create_timer(1.2).timeout

	sprite.flip_h = true
	await get_tree().create_timer(1.3).timeout

	sprite.flip_h = false
	await get_tree().create_timer(0.3).timeout

	is_intro = false
	auto_run = true

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta

	if is_intro:
		velocity.x = 0
	else:
		if Input.is_action_just_pressed("ui_accept") and is_on_floor():
			velocity.y = JUMP_VELOCITY

		if auto_run:
			velocity.x = SPEED
			sprite.flip_h = false
		else:
			var direction := Input.get_axis("ui_left", "ui_right")
			if direction:
				velocity.x = direction * SPEED
				sprite.flip_h = (direction < 0)
			else:
				velocity.x = move_toward(velocity.x, 0, SPEED)

	update_animations()
	move_and_slide()

	if auto_run and global_position.x > RESET_X:
		run_intro_sequence()

func update_animations():
	if not is_on_floor():
		sprite.play("Jumping")
	elif is_intro:
		sprite.play("Stand")
	elif abs(velocity.x) > 0.1:
		sprite.play("Running")
	else:
		sprite.play("Stand")
