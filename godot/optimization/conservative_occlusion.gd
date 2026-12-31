extends RefCounted
## Occlusion only: never changes visible mesh, material, shadow, collision or LOD.
## Caller opts into native viewport occlusion separately. Call after world construction.
## Interior proxy children inherit art visibility and move with their authored room.
const MARKER := "VerifiedStaticOcclusion"

static func _slab(a: float,b: float,c: float,d: float,e: float,f: float) -> AABB:
	return AABB(Vector3(a,c,e),Vector3(b-a,d-c,f-e))

static func inn_boxes() -> Array[AABB]:
	# Actual lime plaster in both InnStructure and LOD1, in holder-local space.
	var result: Array[AABB] = []
	for x in [-4.4475,4.4475]:
		for z in [Vector2(2.83,3.91),Vector2(5.33,8.41),Vector2(9.83,11.58)]:
			result.append(_slab(x-.005,x+.005,.10,3.16,z.x-7.2,z.y-7.2))
		for z in [4.62,9.12]:
			for y in [Vector2(.10,1.08),Vector2(2.33,3.16)]:
				result.append(_slab(x-.005,x+.005,y.x,y.y,z-.63-7.2,z+.63-7.2))
	result.append(_slab(-4.37,4.37,.10,3.16,11.639-7.2,11.651-7.2))
	for x in [Vector2(-4.38,-1.19),Vector2(1.19,4.38)]:
		result.append(_slab(x.x,x.y,.10,3.16,2.709-7.2,2.721-7.2))
	result.append(_slab(-1.07,1.07,2.40,3.16,2.709-7.2,2.721-7.2))
	result.append(_slab(-4.37,4.37,3.24,3.26,2.83-7.2,11.55-7.2))
	return result

static func merchant_boxes() -> Array[AABB]:
	# Exact local coordinates from the merchant's opaque plaster GLB surface.
	var result: Array[AABB] = []
	for spans in [[-1.85,-1.05,.26,2.88],[-.02,1.85,.26,2.88],[-1.05,-.02,.26,1.],[ -1.05,-.02,1.92,2.88]]:
		result.append(_slab(-2.39,-2.38,spans[2],spans[3],spans[0],spans[1]))
	for spans in [[-1.85,-1.48,.26,2.88],[-.74,.50,.26,2.88],[1.62,1.85,.26,2.88],[-1.40,-.74,.26,.38],[-1.40,-.74,1.02,2.88],[.50,1.62,.26,1.],[.50,1.62,1.92,2.88]]:
		result.append(_slab(2.38,2.39,spans[2],spans[3],spans[0],spans[1]))
	for spans in [[-2.27,-1.90,.26,2.88],[-.18,2.27,.26,2.88],[-1.9,-.18,.26,.85],[-1.9,-.18,2.06,2.88]]:
		result.append(_slab(spans[0],spans[1],spans[2],spans[3],-1.99,-1.98))
	for spans in [[-2.27,-2.23,.26,2.88],[-.62,-.15,.26,2.88],[-.15,2.27,.26,.78],[-.15,2.27,2.28,2.88],[-2.27,2.27,2.62,2.88]]:
		result.append(_slab(spans[0],spans[1],spans[2],spans[3],1.98,1.99))
	return result

static func _add_group(parent: Node3D, boxes: Array[AABB]) -> int:
	if parent == null or parent.has_node(MARKER) or boxes.is_empty():
		return 0
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	# Clockwise-outward faces as seen from outside, Godot front-face convention.
	const FACES := [0,1,3, 0,3,2, 4,6,7, 4,7,5, 0,4,5, 0,5,1, 2,3,7, 2,7,6, 0,2,6, 0,6,4, 1,5,7, 1,7,3]
	for box in boxes:
		var offset := vertices.size()
		for i in range(8):
			vertices.push_back(box.position + Vector3(box.size.x if i&1 else 0.,box.size.y if i&2 else 0.,box.size.z if i&4 else 0.))
		for index in FACES:
			indices.push_back(offset+index)
	var data := ArrayOccluder3D.new()
	data.set_arrays(vertices,indices)
	var proxy := OccluderInstance3D.new()
	proxy.name = MARKER
	proxy.occluder = data
	parent.add_child(proxy)
	return boxes.size()

static func _verified_opaque_box(world: Node3D, center: Vector3, size: Vector3) -> MeshInstance3D:
	# Fail closed: source shape must match a visible, opaque, unrotated original
	# BoxMesh exactly. Never use mere collision boxes as occlusion geometry.
	for child in world.get_children():
		var mesh_node := child as MeshInstance3D
		if mesh_node == null or not mesh_node.visible:
			continue
		var mesh := mesh_node.mesh as BoxMesh
		var material := mesh_node.material_override as BaseMaterial3D
		if mesh == null or material == null or material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			continue
		if not mesh_node.position.is_equal_approx(center) or not mesh.size.is_equal_approx(size):
			continue
		if not mesh_node.rotation.is_zero_approx() or not mesh_node.scale.is_equal_approx(Vector3.ONE):
			continue
		return mesh_node
	return null


# Verified authored geometry, both imported LODs. Source rectangles were clipped
# to their shared opaque intersection and ray-tested from each boundary.
# No collision-derived volumes, no movable gate leaves, no glass / doors / windows.
# Geometry/material hashes fail closed if a subsequent import modifies these surfaces.
const VERIFIED_AUTHORING := {
	"FortWall": {
		"boxes": [
			[
				-2.94,
				2.94,
				0.7,
				3.04,
				-0.473,
				0.473
			]
		],
		"sha": [
			"714f2963671810d4eec10e1e654fe748dd907ab599640fc99a2a6ad4dd934f7b",
			"9ce0994e692558e4cba46c78d425cef8e066c5b6d2f322e551b318d82de0f73b"
		]
	},
	"FortWallShort": {
		"boxes": [
			[
				-1.74,
				1.74,
				0.7,
				3.04,
				-0.473,
				0.473
			]
		],
		"sha": [
			"4e51f259ff4695faf703de9c651a7062540b71e563133bfd15850fa09f5bcacf",
			"45aa0cda36bb580d8ff7ad00685315bf83bc3cbb08b8837fcb423abb9414287b"
		]
	},
	"TowerStone": {
		"boxes": [
			[
				-1.01,
				1.01,
				2.44,
				4.49,
				1.192,
				1.412
			],
			[
				-1.01,
				1.01,
				2.44,
				4.49,
				-1.412,
				-1.192
			],
			[
				1.322,
				1.542,
				0.06,
				2.34,
				-0.88,
				0.88
			],
			[
				-1.542,
				-1.322,
				0.06,
				2.34,
				-0.88,
				0.88
			]
		],
		"sha": [
			"508595586f136636c3bc0a06fe7e80bb46b9d92742e6c33fa85b048c23558d5b",
			"fe4d68aa91430aa940a305b3b428734a849e926a27cb375a7e4748f0fa7ead92"
		]
	},
	"TowerHalfTimber": {
		"boxes": [
			[
				-1.45,
				1.45,
				0.06,
				2.04,
				1.162,
				1.382
			],
			[
				-1.45,
				1.45,
				0.06,
				2.04,
				-1.382,
				-1.162
			],
			[
				1.242,
				1.462,
				2.28,
				3.98,
				-1.37,
				1.37
			],
			[
				-1.462,
				-1.242,
				2.28,
				3.98,
				-1.37,
				1.37
			]
		],
		"sha": [
			"de0be1dd9f291457f0a66e3760485b2efea946a1230f5b4fbaa6e5d009620fd1",
			"4be2f0d045a47ac492334e67fbdc3cfebd60f486eda87ae8468fb9cd13079866"
		]
	},
	"Gate": {
		"boxes": [
			[
				-2.34,
				-0.22,
				5.3,
				6.06,
				0.695,
				1.125
			],
			[
				0.22,
				2.34,
				5.3,
				6.06,
				0.695,
				1.125
			],
			[
				-2.34,
				-0.22,
				5.3,
				6.06,
				-1.125,
				-0.695
			],
			[
				0.22,
				2.34,
				5.3,
				6.06,
				-1.125,
				-0.695
			]
		],
		"sha": [
			"a1fa13b0902077ad3b59cbb1d0467d832d063dbb088f3e81babf2b354d2ac803",
			"86d332c82cde3e723f25b506a0d1d012c18bced6587943d153bbc0a9c4965f08"
		]
	},
	"Church": {
		"boxes": [
			[
				-1.35,
				-1.16,
				0.08,
				5.54,
				1.91,
				3.63
			],
			[
				1.16,
				1.35,
				0.08,
				5.54,
				1.91,
				3.63
			],
			[
				-2.98,
				-2.68,
				0.08,
				1.34,
				-3.79,
				1.79
			],
			[
				2.68,
				2.98,
				0.08,
				1.34,
				-3.79,
				1.79
			],
			[
				-1.32,
				1.32,
				3.11,
				5.54,
				3.72,
				4.01
			],
			[
				-2.6,
				2.6,
				0.08,
				1.26,
				-3.91,
				-3.68
			]
		],
		"sha": [
			"5d145453b632be012421cd55f1aefcdd3261ab21dca44955bf5d3ac4e9e86882",
			"e540fd34c733efa6659ed28621c25643d14ac79132e9d6e8a67e73c3e27b7742"
		]
	},
	"Rathaus": {
		"boxes": [
			[
				-1.39,
				1.39,
				-0.39,
				1.16,
				-3.29,
				-3.05
			],
			[
				2.85,
				3.09,
				-0.39,
				1.16,
				-1.31,
				1.31
			],
			[
				-3.09,
				-2.85,
				-0.39,
				1.16,
				-1.31,
				1.31
			],
			[
				-1.39,
				1.39,
				1.28,
				2.49,
				-3.29,
				-3.05
			],
			[
				2.85,
				3.09,
				1.28,
				2.49,
				-1.31,
				1.31
			],
			[
				-3.09,
				-2.85,
				1.28,
				2.49,
				-1.31,
				1.31
			]
		],
		"sha": [
			"9bb88869e9f81a77682cedf12cf56913a6f50abd956e3c9a06b8c5c342e5d3c7",
			"9db226df09988f2b2b9248d88e18177ef141c05d7d03497b0beaa0ca3f999a60"
		]
	},
	"Forge": {
		"boxes": [
			[
				-2.565,
				2.565,
				1.1,
				2.54,
				-2.355,
				-2.185
			],
			[
				-2.6,
				-2.44,
				1.088,
				2.472,
				-2.212,
				2.212
			],
			[
				2.44,
				2.6,
				1.088,
				2.472,
				-2.212,
				2.212
			],
			[
				-2.545,
				2.545,
				0.115,
				0.865,
				-2.4,
				-2.14
			],
			[
				-2.68,
				-2.36,
				0.115,
				0.865,
				-2.195,
				2.195
			],
			[
				2.36,
				2.68,
				0.115,
				0.865,
				-2.195,
				2.195
			]
		],
		"sha": [
			"51152ab578366ace58de1d742beb5505752b05a469830d8c30ea81de9d0a9f5a",
			"6353ac867ec2a3324f6ab8bc7b2cf6fd1eed26fe6fdc8a4367d75490781d3054"
		]
	},
	"NobleManor": {
		"boxes": [
			[
				-3.29,
				3.29,
				0.084,
				1.04,
				-3.102,
				-2.85
			],
			[
				3.05,
				3.302,
				0.084,
				1.0,
				-3.09,
				3.09
			],
			[
				-3.302,
				-3.05,
				0.084,
				1.0,
				-3.09,
				3.09
			],
			[
				-3.29,
				1.71,
				1.16,
				2.09,
				-3.102,
				-2.85
			]
		],
		"sha": [
			"85c595345e1591e48cc77dae5847eb23f9d278eec0359e9833db5102010b86d4",
			"0fb0770ece02a1c366e5801ec7eb1d44640361876f64b4151f5602d10141cbd8"
		]
	}
}


static func _authored_signature(visual: Node3D) -> String:
	if visual == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for mi: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		# Compose local transforms instead of world transforms (stable across rotations/positions).
		var rel: Transform3D = mi.transform
		var node: Node = mi.get_parent()
		while node != visual:
			if not node is Node3D:
				return ""
			rel = (node as Node3D).transform * rel
			node = node.get_parent()
		ctx.update(str(rel).to_utf8_buffer())
		if mi.mesh == null or mi.material_override != null or not mi.visible:
			return ""
		for idx in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(idx)
			if mat == null or mi.get_surface_override_material(idx) != null:
				return ""
			var arrays := mi.mesh.surface_get_arrays(idx)
			ctx.update(str([mat.resource_name, (mat as BaseMaterial3D).transparency if mat is BaseMaterial3D else -1]).to_utf8_buffer())
			if not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array or not arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
				return ""
			ctx.update((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).to_byte_array())
			ctx.update((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).to_byte_array())
	return ctx.finish().hex_encode()

static func _add_verified_art(art: Node3D, checked: Dictionary) -> int:
	if art == null or art.has_node(MARKER) or art.has_method("economy_stats"):
		return 0
	var id := String(art.get("building_type"))
	if not VERIFIED_AUTHORING.has(id) or not art.scale.is_equal_approx(Vector3.ONE):
		return 0
	var model := art.get("model") as PackedScene
	var low_model := art.get("low_model") as PackedScene
	var visual := art.get("visual") as Node3D
	var low_visual := art.get("low_visual") as Node3D
	if model == null or low_model == null or visual == null or low_visual == null:
		return 0
	var folder := "fortifications" if id in ["FortWall", "FortWallShort", "TowerStone", "TowerHalfTimber", "Gate"] else "landmarks"
	var prefix := "res://assets/" + folder + "/" + id
	if model.resource_path != prefix + ".glb" or low_model.resource_path != prefix + "_LOD1.glb":
		return 0
	if not visual.transform.is_equal_approx(Transform3D.IDENTITY) or not low_visual.transform.is_equal_approx(Transform3D.IDENTITY):
		return 0
	# A cached resource signature does not excuse alterations to an individual
	# instance. These authored GLBs have identity transform on every child node.
	for source in [visual, low_visual]:
		for child: Node3D in source.find_children("*", "Node3D", true, false):
			if not child.transform.is_equal_approx(Transform3D.IDENTITY) or not child.visible:
				return 0
			var mi := child as MeshInstance3D
			if mi != null:
				if mi.mesh == null or mi.material_override != null:
					return 0
				for idx in mi.mesh.get_surface_count():
					if mi.get_surface_override_material(idx) != null:
						return 0
	var row: Dictionary = VERIFIED_AUTHORING[id]
	# The world instances exactly the same PackedScene resources for repeating
	# wall modules and towers; hash each pair once, only on explicit opt-in.
	var key := str(model.get_instance_id()) + ":" + str(low_model.get_instance_id())
	if not checked.has(key):
		checked[key] = [_authored_signature(visual), _authored_signature(low_visual)] == row.sha
	if not checked[key]:
		return 0
	var boxes: Array[AABB] = []
	for q in row.boxes:
		boxes.append(_slab(q[0], q[1], q[2], q[3], q[4], q[5]))
	return _add_group(art, boxes)

static func _install_authored(world: Node3D) -> int:
	var checked := {}
	var count := 0
	for holder_name in ["ValdenburgFortifications", "CivicLandmarks"]:
		var holder := world.get_node_or_null(holder_name)
		if holder == null:
			continue
		for candidate in holder.get("arts"):
			if candidate is Node3D:
				count += _add_verified_art(candidate, checked)
	return count

static func install(world: Node3D) -> int:
	if world == null:
		return 0
	var count := 0
	var inn := world.get_node_or_null("InnTimberAndPlanks") as Node3D
	if inn != null and inn.position.is_equal_approx(Vector3(0,0,7.2)):
		count += _add_group(inn,inn_boxes())
	var merchant := world.get_node_or_null("MerchantGroundFloor/MerchantRoomArt") as Node3D
	if merchant != null:
		count += _add_group(merchant,merchant_boxes())
	# These source meshes are opaque closed boxes, not merely colliders.
	var specs := [
		[Vector3(8.3,2.35,.7),Vector3(5.2,4.7,4.9)],
		[Vector3(-8.3,2.30,-5.7),Vector3(5.,4.6,5.4)],
		[Vector3(-8.7,2.,-12.1),Vector3(4.8,4.,5.2)],
		[Vector3(8.6,2.05,-12.),Vector3(4.8,4.1,4.9)],
		[Vector3(0,1.6,-20),Vector3(7,3.2,.3)],
		[Vector3(-3.45,1.6,-16.65),Vector3(.35,3.2,6.7)],
		[Vector3(3.45,1.6,-16.65),Vector3(.35,3.2,6.7)],
		[Vector3(-2.25,1.6,-13.3),Vector3(2.4,3.2,.4)],
		[Vector3(2.25,1.6,-13.3),Vector3(2.4,3.2,.4)],
		[Vector3(0,3.3,-16.64),Vector3(7.43,.22,7.)]
	]
	for spec in specs:
		var parent := _verified_opaque_box(world,spec[0],spec[1])
		if parent == null:
			continue
		# 6 cm clearance on every side, entirely inside source geometry.
		var size: Vector3 = spec[1] - Vector3.ONE*.12
		count += _add_group(parent,[AABB(-size*.5,size)])
	count += _install_authored(world)
	return count
