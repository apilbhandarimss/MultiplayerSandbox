extends Node3D

func _ready() -> void:
	var mesh_instance := get_node_or_null("Mesh") as MeshInstance3D

	if mesh_instance == null:
		push_error("MeshInstance3D not found at child path: Mesh")
		return

	var body := StaticBody3D.new()
	body.name = "HutCollision"
	add_child(body)

	var collision := CollisionShape3D.new()
	collision.shape = mesh_instance.mesh.create_trimesh_shape()
	body.add_child(collision)

	collision.global_transform = mesh_instance.global_transform
