class_name AegisRenderer3D
extends Node3D

## Ultra-fast Mobile 3D Orbital Renderer for AegisCore (Godot 4.7.2 gl_compatibility).
## Achieves <= 14 total 3D draw calls even during dense Wave 30+ sieges with 250 enemies,
## 300 laser bolts, 200 hit-sparks, and a 220-star backdrop via MultiMeshInstance3D,
## sub-frame alpha interpolation for butter-smooth 120Hz+ rendering,
## Quality Presets (Low/Med/High), and OLED Low-Power Dimmer Mode (15 FPS).

const DefenseEngineScript := preload("res://scripts/defense_engine.gd")

const QUALITY_LOW := 0
const QUALITY_MED := 1
const QUALITY_HIGH := 2

const MAX_BOLT_SPARK_INSTANCES := DefenseEngineScript.MAX_BOLTS + DefenseEngineScript.MAX_SPARKS
const MAX_PROTECTORS_VIS := 64
const MAX_WARDENS_VIS := 16
const STARFIELD_COUNT := 220

# Bright Neon Palette
const PALETTE_STD: Array[Color] = [
	Color(0.13, 0.83, 0.93, 1.0), # 0: Cyan (Scout / Player Bolt)
	Color(0.98, 0.80, 0.08, 1.0), # 1: Gold (Dart / Crit)
	Color(0.75, 0.52, 0.99, 1.0), # 2: Violet (Artillery / Enemy Bolt)
	Color(0.98, 0.44, 0.52, 1.0), # 3: Coral (Bastion)
	Color(0.94, 0.22, 0.27, 1.0), # 4: Crimson (Warden Boss)
	Color(0.20, 0.83, 0.60, 1.0), # 5: Emerald (Protector)
	Color(0.97, 0.98, 0.99, 1.0), # 6: White (Flash)
]

# Dimmed OLED Low-Power Palette (minimal OLED emission)
const PALETTE_OLED: Array[Color] = [
	Color(0.05, 0.32, 0.38, 1.0),
	Color(0.38, 0.28, 0.03, 1.0),
	Color(0.28, 0.16, 0.42, 1.0),
	Color(0.42, 0.14, 0.19, 1.0),
	Color(0.45, 0.08, 0.10, 1.0),
	Color(0.06, 0.34, 0.22, 1.0),
	Color(0.42, 0.46, 0.52, 1.0),
]

var quality_preset: int = QUALITY_MED
var oled_dimmer: bool = false
var _spark_render_cap: int = 140
var _anim_time: float = 0.0
var last_sync_alpha: float = 1.0

# Scene nodes
var camera: Camera3D
var world_env: WorldEnvironment
var env_res: Environment
var key_light: DirectionalLight3D
var core_light: OmniLight3D

# Arena + Starfield + Articulated 3D Turret (7 draw calls total)
var deck_mesh_inst: MeshInstance3D
var deck_mat: StandardMaterial3D
var range_ring_inst: MeshInstance3D
var range_ring_mat: StandardMaterial3D
var mm_starfield: MultiMeshInstance3D
var starfield_mat: StandardMaterial3D
var core_pedestal_inst: MeshInstance3D
var core_pedestal_mat: StandardMaterial3D
var mm_gyro_rings: MultiMeshInstance3D
var gyro_mat: StandardMaterial3D
var mm_barrels: MultiMeshInstance3D
var barrel_mat: StandardMaterial3D
var shield_dome_inst: MeshInstance3D
var shield_dome_mat: StandardMaterial3D

# Instanced Enemies + Protector Shields + Bolts/Sparks (7 draw calls max)
var mm_scouts_bastions: MultiMeshInstance3D
var mm_darts: MultiMeshInstance3D
var mm_artillery: MultiMeshInstance3D
var mm_protectors: MultiMeshInstance3D
var mm_wardens: MultiMeshInstance3D
var mm_protector_shields: MultiMeshInstance3D
var mm_bolts_sparks: MultiMeshInstance3D

var _enemy_mat: StandardMaterial3D
var _protector_shield_mat: StandardMaterial3D
var _bolt_spark_mat: StandardMaterial3D


func _ready() -> void:
	_build_environment_and_camera()
	_build_arena()
	_build_articulated_turret()
	_build_enemy_and_fx_multimeshes()
	set_quality(quality_preset)
	set_oled_dimmer(oled_dimmer)


func _build_environment_and_camera() -> void:
	env_res = Environment.new()
	env_res.background_mode = Environment.BG_COLOR
	env_res.background_color = Color(0.010, 0.018, 0.042, 1.0)
	env_res.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_res.ambient_light_color = Color(0.24, 0.36, 0.58, 1.0)
	env_res.ambient_light_energy = 0.82
	env_res.tonemap_mode = Environment.TONE_MAPPER_ACES
	env_res.tonemap_exposure = 1.10
	env_res.glow_enabled = true
	env_res.glow_intensity = 0.62
	env_res.glow_bloom = 0.16
	env_res.glow_hdr_threshold = 0.88

	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env_res
	add_child(world_env)

	# Mobile-friendly unshadowed key light (zero shadow map draw calls!)
	key_light = DirectionalLight3D.new()
	key_light.name = "KeyLight"
	key_light.light_color = Color(0.88, 0.94, 1.0, 1.0)
	key_light.light_energy = 1.25
	key_light.shadow_enabled = false
	key_light.rotation_degrees = Vector3(-56.0, 28.0, 0.0)
	add_child(key_light)

	core_light = OmniLight3D.new()
	core_light.name = "CoreLight"
	core_light.position = Vector3(0.0, 3.2, 0.0)
	core_light.light_color = Color(0.18, 0.85, 0.98, 1.0)
	core_light.light_energy = 2.1
	core_light.omni_range = 16.0
	core_light.shadow_enabled = false
	add_child(core_light)

	# Portrait-tuned angled 3D orbital camera (arena framed cleanly in reclaimed open viewport)
	camera = Camera3D.new()
	camera.name = "OrbitalCamera"
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = 50.0
	camera.near = 1.0
	camera.far = 160.0
	camera.current = true
	add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 41.2, 31.6), Vector3(0.0, 0.0, 4.4), Vector3.UP)


func _build_arena() -> void:
	# 1. Dark-OLED Tactical Grid Deck (single draw call with exact centered planar UVs)
	var deck_mesh := _build_orbital_deck_mesh(DefenseEngineScript.WORLD_RADIUS + 0.7, 0.45, 64)

	deck_mat = StandardMaterial3D.new()
	deck_mat.albedo_texture = _generate_oled_grid_texture()
	deck_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	deck_mat.roughness = 0.85
	deck_mat.metallic = 0.15
	deck_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	deck_mesh_inst = MeshInstance3D.new()
	deck_mesh_inst.name = "OLEDGridDeck"
	deck_mesh_inst.mesh = deck_mesh
	deck_mesh_inst.material_override = deck_mat
	deck_mesh_inst.position = Vector3(0.0, -0.02, 0.0)
	deck_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(deck_mesh_inst)

	# 1b. Crisp Deep-Space Starfield Backdrop (single MultiMesh = 1 draw call)
	_build_starfield()

	# 2. Glowing Circular Attack Range Ring (dynamically scaled to engine.stat_range)
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.985
	ring_mesh.outer_radius = 1.015
	ring_mesh.rings = 48
	ring_mesh.ring_segments = 6

	range_ring_mat = StandardMaterial3D.new()
	range_ring_mat.albedo_color = Color(0.13, 0.88, 0.98, 0.85)
	range_ring_mat.emission_enabled = true
	range_ring_mat.emission = Color(0.13, 0.88, 0.98, 1.0)
	range_ring_mat.emission_energy_multiplier = 1.65
	range_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	range_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	range_ring_inst = MeshInstance3D.new()
	range_ring_inst.name = "AttackRangeRing"
	range_ring_inst.mesh = ring_mesh
	range_ring_inst.material_override = range_ring_mat
	range_ring_inst.position = Vector3(0.0, 0.06, 0.0)
	range_ring_inst.scale = Vector3(12.5, 0.18, 12.5)
	range_ring_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(range_ring_inst)


func _build_articulated_turret() -> void:
	# 3. Core Pedestal + Central Neon Energy Crystal (1 combined vertex-colored ArrayMesh)
	core_pedestal_mat = StandardMaterial3D.new()
	core_pedestal_mat.vertex_color_use_as_albedo = true
	core_pedestal_mat.roughness = 0.35
	core_pedestal_mat.metallic = 0.45
	core_pedestal_mat.emission_enabled = true
	core_pedestal_mat.emission = Color(0.06, 0.38, 0.50, 1.0)
	core_pedestal_mat.emission_energy_multiplier = 0.8

	core_pedestal_inst = MeshInstance3D.new()
	core_pedestal_inst.name = "AegisCorePedestal"
	core_pedestal_inst.mesh = _build_core_pedestal_mesh()
	core_pedestal_inst.material_override = core_pedestal_mat
	core_pedestal_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(core_pedestal_inst)

	# 4. Counter-Rotating Glowing Energy Gyro Rings + Priority Target Reticle (3 instances = 1 draw call)
	var gyro_mesh := TorusMesh.new()
	gyro_mesh.inner_radius = 0.90
	gyro_mesh.outer_radius = 1.02
	gyro_mesh.rings = 28
	gyro_mesh.ring_segments = 6

	gyro_mat = StandardMaterial3D.new()
	gyro_mat.vertex_color_use_as_albedo = true
	gyro_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var gyro_mm := MultiMesh.new()
	gyro_mm.transform_format = MultiMesh.TRANSFORM_3D
	gyro_mm.use_colors = true
	gyro_mm.mesh = gyro_mesh
	gyro_mm.instance_count = 3
	gyro_mm.visible_instance_count = 2

	mm_gyro_rings = MultiMeshInstance3D.new()
	mm_gyro_rings.name = "GyroRingsMultiMesh"
	mm_gyro_rings.multimesh = gyro_mm
	mm_gyro_rings.material_override = gyro_mat
	mm_gyro_rings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm_gyro_rings.custom_aabb = AABB(Vector3(-28.0, -4.0, -28.0), Vector3(56.0, 16.0, 56.0))
	add_child(mm_gyro_rings)

	# 5. Articulated Twin Recoiling Barrels + Breech Housing (3 instances in 1 MultiMesh = 1 draw call)
	var barrel_box := BoxMesh.new()
	barrel_box.size = Vector3(1.0, 1.0, 1.0)

	barrel_mat = StandardMaterial3D.new()
	barrel_mat.vertex_color_use_as_albedo = true
	barrel_mat.roughness = 0.30
	barrel_mat.metallic = 0.65

	var barrel_mm := MultiMesh.new()
	barrel_mm.transform_format = MultiMesh.TRANSFORM_3D
	barrel_mm.use_colors = true
	barrel_mm.mesh = barrel_box
	barrel_mm.instance_count = 3

	mm_barrels = MultiMeshInstance3D.new()
	mm_barrels.name = "TwinBarrelsMultiMesh"
	mm_barrels.multimesh = barrel_mm
	mm_barrels.material_override = barrel_mat
	mm_barrels.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mm_barrels)

	# 6. Pulsing Translucent 3D Shield Dome (1 draw call)
	var dome_mesh := SphereMesh.new()
	dome_mesh.radius = DefenseEngineScript.CORE_RADIUS
	dome_mesh.height = DefenseEngineScript.CORE_RADIUS * 1.9
	dome_mesh.radial_segments = 24
	dome_mesh.rings = 12

	shield_dome_mat = StandardMaterial3D.new()
	shield_dome_mat.albedo_color = Color(0.15, 0.85, 0.98, 0.16)
	shield_dome_mat.emission_enabled = true
	shield_dome_mat.emission = Color(0.15, 0.85, 0.98, 1.0)
	shield_dome_mat.emission_energy_multiplier = 0.95
	shield_dome_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shield_dome_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	shield_dome_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shield_dome_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	shield_dome_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	shield_dome_inst = MeshInstance3D.new()
	shield_dome_inst.name = "CoreShieldDome"
	shield_dome_inst.mesh = dome_mesh
	shield_dome_inst.material_override = shield_dome_mat
	shield_dome_inst.position = Vector3(0.0, 0.45, 0.0)
	shield_dome_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shield_dome_inst)


func _build_enemy_and_fx_multimeshes() -> void:
	# Shared low-cost faceted vertex-color material for all enemy polyhedra
	_enemy_mat = StandardMaterial3D.new()
	_enemy_mat.vertex_color_use_as_albedo = true
	_enemy_mat.roughness = 0.35
	_enemy_mat.metallic = 0.25

	# 7. Scouts + Bastions (Chamfered / Faceted Cube Polyhedra)
	var cube_mesh := BoxMesh.new()
	cube_mesh.size = Vector3(1.0, 1.0, 1.0)
	mm_scouts_bastions = _create_multimesh_node("EnemiesScoutsBastions", cube_mesh, _enemy_mat, DefenseEngineScript.MAX_ENEMIES)

	# 8. Darts (Sharp 3D Pyramid/Arrow Polyhedra)
	mm_darts = _create_multimesh_node("EnemiesDarts", _build_dart_pyramid_mesh(), _enemy_mat, DefenseEngineScript.MAX_ENEMIES)

	# 9. Artillery (Hexagonal Mortar Prism Polyhedra)
	var hex_mesh := CylinderMesh.new()
	hex_mesh.top_radius = 0.55
	hex_mesh.bottom_radius = 0.72
	hex_mesh.height = 0.95
	hex_mesh.radial_segments = 6
	hex_mesh.rings = 1
	mm_artillery = _create_multimesh_node("EnemiesArtillery", hex_mesh, _enemy_mat, DefenseEngineScript.MAX_ENEMIES)

	# 10. Protectors (Faceted Octahedron Polyhedra)
	mm_protectors = _create_multimesh_node("EnemiesProtectors", _build_octahedron_mesh(0.85), _enemy_mat, MAX_PROTECTORS_VIS)

	# 11. Warden Bosses (Spiky Double-Octahedron Boss Crystal)
	mm_wardens = _create_multimesh_node("EnemiesWardenBosses", _build_boss_star_mesh(), _enemy_mat, MAX_WARDENS_VIS)

	# 12. Protector Shield Aura Spheres (Translucent Emerald Domes)
	var aura_mesh := SphereMesh.new()
	aura_mesh.radius = DefenseEngineScript.PROTECTOR_AURA_RADIUS
	aura_mesh.height = DefenseEngineScript.PROTECTOR_AURA_RADIUS * 1.4
	aura_mesh.radial_segments = 20
	aura_mesh.rings = 10

	_protector_shield_mat = StandardMaterial3D.new()
	_protector_shield_mat.vertex_color_use_as_albedo = true
	_protector_shield_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_protector_shield_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_protector_shield_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_protector_shield_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_protector_shield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm_protector_shields = _create_multimesh_node("ProtectorAuraSpheres", aura_mesh, _protector_shield_mat, MAX_PROTECTORS_VIS)

	# 13. Combined Instanced Laser Bolts + Hit-Spark Bursts (1 draw call for 500 instances!)
	var bolt_mesh := BoxMesh.new()
	bolt_mesh.size = Vector3(1.0, 1.0, 1.0)
	_bolt_spark_mat = StandardMaterial3D.new()
	_bolt_spark_mat.vertex_color_use_as_albedo = true
	_bolt_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm_bolts_sparks = _create_multimesh_node("LaserBoltsAndSparks", bolt_mesh, _bolt_spark_mat, MAX_BOLT_SPARK_INSTANCES)


func _create_multimesh_node(node_name: String, mesh: Mesh, mat: Material, capacity: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = capacity
	mm.visible_instance_count = 0

	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Wide fixed AABB so Godot never stalls recomputing per-frame culling bounds
	mmi.custom_aabb = AABB(Vector3(-28.0, -4.0, -28.0), Vector3(56.0, 16.0, 56.0))
	add_child(mmi)
	return mmi


func set_quality(preset: int) -> void:
	quality_preset = clampi(preset, QUALITY_LOW, QUALITY_HIGH)
	var vp := get_viewport()

	if oled_dimmer:
		_apply_oled_visuals()
		return

	match quality_preset:
		QUALITY_LOW:
			env_res.glow_enabled = false
			core_light.visible = false
			_spark_render_cap = 60
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_DISABLED
				vp.scaling_3d_scale = 0.80
		QUALITY_MED:
			env_res.glow_enabled = true
			env_res.glow_intensity = 0.55
			env_res.glow_bloom = 0.14
			core_light.visible = true
			_spark_render_cap = 140
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_DISABLED
				vp.scaling_3d_scale = 1.0
		QUALITY_HIGH:
			env_res.glow_enabled = true
			env_res.glow_intensity = 0.90
			env_res.glow_bloom = 0.24
			core_light.visible = true
			_spark_render_cap = DefenseEngineScript.MAX_SPARKS
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_2X
				vp.scaling_3d_scale = 1.0


func set_oled_dimmer(enabled: bool) -> void:
	oled_dimmer = enabled
	# Unlock native display refresh (120Hz+ with VSync) when OLED battery saver is off
	Engine.max_fps = 15 if enabled else 0
	if enabled:
		_apply_oled_visuals()
	else:
		env_res.background_color = Color(0.010, 0.018, 0.042, 1.0)
		if mm_starfield != null:
			mm_starfield.visible = true
		_enemy_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		deck_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
		core_pedestal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		barrel_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		set_quality(quality_preset)


func _apply_oled_visuals() -> void:
	env_res.background_color = Color(0.0, 0.0, 0.0, 1.0)
	env_res.glow_enabled = false
	core_light.visible = false
	if mm_starfield != null:
		mm_starfield.visible = false
	_spark_render_cap = 32
	_enemy_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_pedestal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	barrel_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	deck_mat.albedo_color = Color(0.28, 0.34, 0.42, 1.0)
	var vp := get_viewport()
	if vp != null:
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.scaling_3d_scale = 0.75


func screen_to_deck(screen_pos: Vector2) -> Vector2:
	if camera == null:
		return Vector2.ZERO
	var ray_orig := camera.project_ray_origin(screen_pos)
	var ray_dir := camera.project_ray_normal(screen_pos)
	if absf(ray_dir.y) < 0.0001:
		return Vector2.ZERO
	var t := -ray_orig.y / ray_dir.y
	if t <= 0.0:
		return Vector2.ZERO
	var hit := ray_orig + ray_dir * t
	return Vector2(hit.x, hit.z)


func sync_from_engine(engine: DefenseEngineScript, dt: float) -> void:
	_anim_time += dt * (0.4 if oled_dimmer else 1.0)
	var pal: Array[Color] = PALETTE_OLED if oled_dimmer else PALETTE_STD
	var a: float = clampf(engine.interp_alpha, 0.0, 1.0)
	last_sync_alpha = a

	# Slow deep-space starfield orbital drift
	if mm_starfield != null and mm_starfield.visible:
		mm_starfield.rotation.y = _anim_time * 0.018

	# Dynamic muzzle & shield impact flash on core OmniLight
	if core_light.visible:
		core_light.light_energy = 2.1 + engine.muzzle_flash * 1.45 + engine.shield_flash * 2.4
		core_light.light_color = Color(0.18, 0.85, 0.98, 1.0).lerp(Color(1.0, 0.36, 0.42, 1.0), engine.shield_flash * 0.85)

	# 1. Range ring scale & pulse
	var r := engine.stat_range
	range_ring_inst.scale = Vector3(r, 0.16, r)
	var ring_col: Color = pal[DefenseEngineScript.COL_CYAN]
	range_ring_mat.albedo_color = Color(ring_col.r, ring_col.g, ring_col.b, 0.42 if oled_dimmer else 0.78)
	range_ring_mat.emission = ring_col

	# 2. Articulated Central AegisCore Turret
	core_pedestal_inst.rotation.y = _anim_time * 0.45

	# Counter-rotating glowing gyro rings
	var gyro_mm := mm_gyro_rings.multimesh
	var outer_basis := Basis.from_euler(Vector3(0.45, _anim_time * 1.35, 0.32)).scaled(Vector3(1.48, 1.48, 1.48))
	gyro_mm.set_instance_transform(0, Transform3D(outer_basis, Vector3(0.0, 1.15, 0.0)))
	gyro_mm.set_instance_color(0, pal[DefenseEngineScript.COL_CYAN] * (1.0 if oled_dimmer else 1.55))

	var inner_basis := Basis.from_euler(Vector3(-0.55, -_anim_time * 2.05, 0.48)).scaled(Vector3(1.12, 1.12, 1.12))
	gyro_mm.set_instance_transform(1, Transform3D(inner_basis, Vector3(0.0, 1.15, 0.0)))
	gyro_mm.set_instance_color(1, pal[DefenseEngineScript.COL_GOLD] * (0.9 if oled_dimmer else 1.35))
	var prio_reticle_shown := false

	# Articulated rotating twin barrels with sub-frame alpha interpolation & recoil kickback
	# Note: Engine 2D (x, y) maps to 3D (x, 0, y) so angle = atan2(y, x) maps to rotation.y = -angle
	var yaw := -lerp_angle(engine.prev_turret_angle, engine.turret_angle, a)
	var yaw_basis := Basis(Vector3.UP, yaw)
	var barrel_mm := mm_barrels.multimesh

	# Instance 0: Turret breech housing
	var housing_basis := yaw_basis.scaled(Vector3(1.25, 0.56, 1.18))
	barrel_mm.set_instance_transform(0, Transform3D(housing_basis, Vector3(0.0, 1.52, 0.0)))
	barrel_mm.set_instance_color(0, Color(0.14, 0.22, 0.36, 1.0) if not oled_dimmer else Color(0.06, 0.10, 0.16, 1.0))

	# Instance 1: Left barrel (recoil_left pulls backward along local -X)
	var b_col: Color = pal[DefenseEngineScript.COL_CYAN] * (1.0 + engine.muzzle_flash * 0.8)
	var left_local := Vector3(1.05 - engine.recoil_left * 0.38, 1.56, -0.36)
	barrel_mm.set_instance_transform(1, Transform3D(yaw_basis.scaled(Vector3(1.38, 0.24, 0.24)), yaw_basis * Vector3(left_local.x, 0.0, left_local.z) + Vector3(0.0, left_local.y, 0.0)))
	barrel_mm.set_instance_color(1, b_col)

	# Instance 2: Right barrel (recoil_right pulls backward along local -X)
	var right_local := Vector3(1.05 - engine.recoil_right * 0.38, 1.56, 0.36)
	barrel_mm.set_instance_transform(2, Transform3D(yaw_basis.scaled(Vector3(1.38, 0.24, 0.24)), yaw_basis * Vector3(right_local.x, 0.0, right_local.z) + Vector3(0.0, right_local.y, 0.0)))
	barrel_mm.set_instance_color(2, b_col)

	# Pulsing Translucent 3D Shield Dome
	var hp_ratio := clampf(engine.core_hp / maxf(1.0, engine.stat_max_hp), 0.0, 1.0)
	var pulse := 1.0 + sin(_anim_time * 3.2) * 0.025 + engine.shield_flash * 0.09
	shield_dome_inst.scale = Vector3(pulse, pulse, pulse)
	var dome_base := pal[DefenseEngineScript.COL_CRIMSON].lerp(pal[DefenseEngineScript.COL_CYAN], hp_ratio)
	if engine.shield_flash > 0.01:
		dome_base = dome_base.lerp(pal[DefenseEngineScript.COL_WHITE], engine.shield_flash * 0.7)
	var dome_alpha := (0.09 if oled_dimmer else 0.18) + engine.shield_flash * 0.32
	shield_dome_mat.albedo_color = Color(dome_base.r, dome_base.g, dome_base.b, dome_alpha)
	shield_dome_mat.emission = dome_base

	# 3. Enemies via MultiMeshInstance3D (zero heap allocations)
	var sb_mm := mm_scouts_bastions.multimesh
	var dart_mm := mm_darts.multimesh
	var art_mm := mm_artillery.multimesh
	var prot_mm := mm_protectors.multimesh
	var ward_mm := mm_wardens.multimesh
	var aura_mm := mm_protector_shields.multimesh

	var c_sb := 0
	var c_dart := 0
	var c_art := 0
	var c_prot := 0
	var c_ward := 0

	var flash_col: Color = pal[DefenseEngineScript.COL_WHITE]
	var aura_col: Color = pal[DefenseEngineScript.COL_EMERALD]
	var aura_tint := Color(aura_col.r, aura_col.g, aura_col.b, 0.07 if oled_dimmer else 0.14)
	var boost := 1.0 if oled_dimmer else 1.25

	var e_active := engine.e_active
	var e_arch := engine.e_arch
	var e_px := engine.e_prev_x
	var e_py := engine.e_prev_y
	var e_x := engine.e_x
	var e_y := engine.e_y
	var e_prot_arr := engine.e_prev_rot
	var e_rot_arr := engine.e_rot
	var e_flash := engine.e_hit_flash
	var e_shld := engine.e_protected
	var e_id := engine.e_id
	var e_rad := engine.e_radius
	var prio_id := engine.priority_target_id
	var one_minus_a := 1.0 - a

	for i in DefenseEngineScript.MAX_ENEMIES:
		if e_active[i] == 0:
			continue
		var arch := e_arch[i]
		var ex := e_px[i] * one_minus_a + e_x[i] * a
		var ez := e_py[i] * one_minus_a + e_y[i] * a
		var erot := lerp_angle(e_prot_arr[i], e_rot_arr[i], a) if arch == DefenseEngineScript.ARCH_DART else (e_prot_arr[i] * one_minus_a + e_rot_arr[i] * a)
		var flash := e_flash[i]
		var is_prot := e_shld[i] == 1
		var is_prio := (prio_id != -1 and e_id[i] == prio_id)
		if is_prio and not prio_reticle_shown:
			var ret_s := (e_rad[i] + 0.55) * (1.0 + sin(_anim_time * 8.0) * 0.08)
			var ret_basis := Basis(Vector3.UP, _anim_time * 3.2).scaled(Vector3(ret_s, 0.35, ret_s))
			gyro_mm.set_instance_transform(2, Transform3D(ret_basis, Vector3(ex, 0.25, ez)))
			gyro_mm.set_instance_color(2, pal[DefenseEngineScript.COL_GOLD] * (1.2 if oled_dimmer else 2.0))
			prio_reticle_shown = true

		match arch:
			DefenseEngineScript.ARCH_SCOUT:
				var s := 0.86 * (1.18 if is_prio else 1.0)
				var b := Basis.from_euler(Vector3(erot * 0.6, erot, erot * 0.35)).scaled(Vector3(s, s, s))
				var col: Color = pal[DefenseEngineScript.COL_CYAN] * boost
				if is_prot:
					col = col.lerp(aura_col, 0.35)
				if flash > 0.01:
					col = col.lerp(flash_col, flash)
				sb_mm.set_instance_transform(c_sb, Transform3D(b, Vector3(ex, 0.56, ez)))
				sb_mm.set_instance_color(c_sb, col)
				c_sb += 1

			DefenseEngineScript.ARCH_BASTION:
				var s := 1.38 * (1.12 if is_prio else 1.0)
				var b := Basis(Vector3.UP, erot).scaled(Vector3(s, s * 0.85, s))
				var col: Color = pal[DefenseEngineScript.COL_CORAL] * boost
				if is_prot:
					col = col.lerp(aura_col, 0.35)
				if flash > 0.01:
					col = col.lerp(flash_col, flash)
				sb_mm.set_instance_transform(c_sb, Transform3D(b, Vector3(ex, 0.68, ez)))
				sb_mm.set_instance_color(c_sb, col)
				c_sb += 1

			DefenseEngineScript.ARCH_DART:
				var s := 0.92 * (1.18 if is_prio else 1.0)
				var b := Basis(Vector3.UP, -erot).scaled(Vector3(s, s, s))
				var col: Color = pal[DefenseEngineScript.COL_GOLD] * boost
				if is_prot:
					col = col.lerp(aura_col, 0.30)
				if flash > 0.01:
					col = col.lerp(flash_col, flash)
				dart_mm.set_instance_transform(c_dart, Transform3D(b, Vector3(ex, 0.52, ez)))
				dart_mm.set_instance_color(c_dart, col)
				c_dart += 1

			DefenseEngineScript.ARCH_ARTILLERY:
				var s := 1.05 * (1.15 if is_prio else 1.0)
				var b := Basis(Vector3.UP, erot).scaled(Vector3(s, s, s))
				var col: Color = pal[DefenseEngineScript.COL_VIOLET] * boost
				if is_prot:
					col = col.lerp(aura_col, 0.30)
				if flash > 0.01:
					col = col.lerp(flash_col, flash)
				art_mm.set_instance_transform(c_art, Transform3D(b, Vector3(ex, 0.58, ez)))
				art_mm.set_instance_color(c_art, col)
				c_art += 1

			DefenseEngineScript.ARCH_PROTECTOR:
				if c_prot < MAX_PROTECTORS_VIS:
					var s := 1.12 * (1.15 if is_prio else 1.0)
					var bob := 0.85 + sin(_anim_time * 3.5 + float(i)) * 0.14
					var b := Basis.from_euler(Vector3(0.3, erot, 0.25)).scaled(Vector3(s, s, s))
					var col: Color = pal[DefenseEngineScript.COL_EMERALD] * (boost * 1.15)
					if flash > 0.01:
						col = col.lerp(flash_col, flash)
					prot_mm.set_instance_transform(c_prot, Transform3D(b, Vector3(ex, bob, ez)))
					prot_mm.set_instance_color(c_prot, col)

					var aura_pulse := 0.98 + sin(_anim_time * 4.0 + float(i)) * 0.03
					aura_mm.set_instance_transform(c_prot, Transform3D(Basis.IDENTITY.scaled(Vector3(aura_pulse, 0.35, aura_pulse)), Vector3(ex, 0.15, ez)))
					aura_mm.set_instance_color(c_prot, aura_tint)
					c_prot += 1

			DefenseEngineScript.ARCH_WARDEN:
				if c_ward < MAX_WARDENS_VIS:
					var pulse_w := 1.0 + sin(_anim_time * 4.2) * 0.06
					var s := 1.65 * pulse_w * (1.1 if is_prio else 1.0)
					var b := Basis.from_euler(Vector3(erot * 0.35, erot, erot * 0.2)).scaled(Vector3(s, s, s))
					var col: Color = pal[DefenseEngineScript.COL_CRIMSON] * (boost * 1.35)
					if is_prot:
						col = col.lerp(aura_col, 0.28)
					if flash > 0.01:
						col = col.lerp(flash_col, flash)
					ward_mm.set_instance_transform(c_ward, Transform3D(b, Vector3(ex, 1.35, ez)))
					ward_mm.set_instance_color(c_ward, col)
					c_ward += 1

	gyro_mm.visible_instance_count = 3 if prio_reticle_shown else 2
	sb_mm.visible_instance_count = c_sb
	dart_mm.visible_instance_count = c_dart
	art_mm.visible_instance_count = c_art
	prot_mm.visible_instance_count = c_prot
	aura_mm.visible_instance_count = c_prot
	ward_mm.visible_instance_count = c_ward

	# 4. Combined Laser Bolts + Hit-Sparks MultiMesh (1 single draw call!)
	var bs_mm := mm_bolts_sparks.multimesh
	var c_bs := 0
	var bolt_boost := 1.0 if oled_dimmer else 1.75

	for i in DefenseEngineScript.MAX_BOLTS:
		if engine.b_active[i] == 0:
			continue
		var bpx := engine.b_prev_x[i]
		var bpy := engine.b_prev_y[i]
		var bx := bpx + (engine.b_x[i] - bpx) * a
		var bz := bpy + (engine.b_y[i] - bpy) * a
		var ang := -atan2(engine.b_vy[i], engine.b_vx[i])
		var is_en := engine.b_is_enemy[i] == 1
		var b_scale := Vector3(0.55, 0.28, 0.28) if is_en else Vector3(1.15, 0.14, 0.14)
		var basis := Basis(Vector3.UP, ang).scaled(b_scale)
		bs_mm.set_instance_transform(c_bs, Transform3D(basis, Vector3(bx, 1.15 if not is_en else 0.72, bz)))
		bs_mm.set_instance_color(c_bs, pal[engine.b_color[i]] * bolt_boost)
		c_bs += 1

	var sparks_drawn := 0
	for i in DefenseEngineScript.MAX_SPARKS:
		if engine.p_active[i] == 0:
			continue
		if sparks_drawn >= _spark_render_cap or c_bs >= MAX_BOLT_SPARK_INSTANCES:
			break
		var life_t := clampf(engine.p_life[i] / maxf(0.01, engine.p_max_life[i]), 0.0, 1.0)
		var sz := engine.p_size[i] * life_t * 1.45
		var basis := Basis.IDENTITY.scaled(Vector3(sz, sz, sz))
		bs_mm.set_instance_transform(c_bs, Transform3D(basis, Vector3(engine.p_x[i], engine.p_z[i], engine.p_y[i])))
		bs_mm.set_instance_color(c_bs, pal[engine.p_color[i]] * (life_t * bolt_boost))
		c_bs += 1
		sparks_drawn += 1

	bs_mm.visible_instance_count = c_bs


func get_active_3d_draw_calls() -> int:
	var calls := 0
	if deck_mesh_inst.visible: calls += 1
	if mm_starfield != null and mm_starfield.visible and mm_starfield.multimesh.visible_instance_count != 0: calls += 1
	if range_ring_inst.visible: calls += 1
	if core_pedestal_inst.visible: calls += 1
	if mm_gyro_rings.visible and mm_gyro_rings.multimesh.visible_instance_count != 0: calls += 1
	if mm_barrels.visible and mm_barrels.multimesh.visible_instance_count != 0: calls += 1
	if shield_dome_inst.visible: calls += 1
	if mm_scouts_bastions.multimesh.visible_instance_count > 0: calls += 1
	if mm_darts.multimesh.visible_instance_count > 0: calls += 1
	if mm_artillery.multimesh.visible_instance_count > 0: calls += 1
	if mm_protectors.multimesh.visible_instance_count > 0: calls += 1
	if mm_wardens.multimesh.visible_instance_count > 0: calls += 1
	if mm_protector_shields.multimesh.visible_instance_count > 0: calls += 1
	if mm_bolts_sparks.multimesh.visible_instance_count > 0: calls += 1
	return calls


func _build_starfield() -> void:
	var star_mesh := BoxMesh.new()
	star_mesh.size = Vector3(1.0, 1.0, 1.0)
	starfield_mat = StandardMaterial3D.new()
	starfield_mat.vertex_color_use_as_albedo = true
	starfield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = star_mesh
	mm.instance_count = STARFIELD_COUNT
	mm.visible_instance_count = STARFIELD_COUNT

	var rng := RandomNumberGenerator.new()
	rng.seed = 0x57A8F1E1
	var star_palette := [
		Color(0.76, 0.90, 1.0, 1.0),
		Color(0.32, 0.85, 0.98, 1.0),
		Color(0.98, 0.86, 0.56, 1.0),
		Color(0.68, 0.62, 1.0, 1.0),
	]
	for i in STARFIELD_COUNT:
		var ang := rng.randf() * TAU
		var rad := rng.randf_range(16.0, 68.0)
		var y_pos := rng.randf_range(-24.0, -4.5)
		var sz := rng.randf_range(0.11, 0.34)
		var pos := Vector3(cos(ang) * rad, y_pos, sin(ang) * rad)
		var basis := Basis.from_euler(Vector3(rng.randf() * PI, rng.randf() * PI, 0.0)).scaled(Vector3(sz, sz, sz))
		mm.set_instance_transform(i, Transform3D(basis, pos))
		var base_c: Color = star_palette[i % star_palette.size()]
		var lum := rng.randf_range(0.45, 1.25)
		mm.set_instance_color(i, Color(base_c.r * lum, base_c.g * lum, base_c.b * lum, 1.0))

	mm_starfield = MultiMeshInstance3D.new()
	mm_starfield.name = "StarfieldBackdrop"
	mm_starfield.multimesh = mm
	mm_starfield.material_override = starfield_mat
	mm_starfield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm_starfield.custom_aabb = AABB(Vector3(-80.0, -30.0, -80.0), Vector3(160.0, 36.0, 160.0))
	add_child(mm_starfield)


func _build_orbital_deck_mesh(radius: float, thickness: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3(0.0, 0.0, 0.0)
	var center_uv := Vector2(0.5, 0.5)
	var bot_r := radius + 0.35
	for i in segments:
		var a0 := (float(i) / float(segments)) * TAU
		var a1 := (float(i + 1) / float(segments)) * TAU
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)

		var p0 := Vector3(c0 * radius, 0.0, s0 * radius)
		var p1 := Vector3(c1 * radius, 0.0, s1 * radius)
		var uv0 := Vector2(0.5 + 0.5 * c0, 0.5 + 0.5 * s0)
		var uv1 := Vector2(0.5 + 0.5 * c1, 0.5 + 0.5 * s1)

		# Top circular tactical surface (Godot CW front-face winding facing +Y)
		st.set_normal(Vector3.UP)
		st.set_uv(center_uv)
		st.add_vertex(center)
		st.set_normal(Vector3.UP)
		st.set_uv(uv0)
		st.add_vertex(p0)
		st.set_normal(Vector3.UP)
		st.set_uv(uv1)
		st.add_vertex(p1)

		# Outer beveled rim skirt (outward CW front-face winding)
		var b0 := Vector3(c0 * bot_r, -thickness, s0 * bot_r)
		var b1 := Vector3(c1 * bot_r, -thickness, s1 * bot_r)
		var n0 := Vector3(c0, 0.25, s0).normalized()
		var n1 := Vector3(c1, 0.25, s1).normalized()
		var rim_uv := Vector2(0.99, 0.5)

		st.set_normal(n0)
		st.set_uv(rim_uv)
		st.add_vertex(b0)
		st.set_normal(n1)
		st.set_uv(rim_uv)
		st.add_vertex(b1)
		st.set_normal(n1)
		st.set_uv(rim_uv)
		st.add_vertex(p1)

		st.set_normal(n0)
		st.set_uv(rim_uv)
		st.add_vertex(b0)
		st.set_normal(n1)
		st.set_uv(rim_uv)
		st.add_vertex(p1)
		st.set_normal(n0)
		st.set_uv(rim_uv)
		st.add_vertex(p0)

	return st.commit()


# =============================================================================
# PROCEDURAL 3D GEOMETRY & BAKED OLED GRID TEXTURE
# =============================================================================
func _generate_oled_grid_texture() -> ImageTexture:
	var sz := 512
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var bg := Color(0.02, 0.035, 0.075, 1.0)
	var grid_col := Color(0.07, 0.22, 0.36, 1.0)
	var ring_col := Color(0.11, 0.45, 0.62, 1.0)
	var rim_col := Color(0.16, 0.78, 0.94, 1.0)
	var center := float(sz) * 0.5
	var max_r := center - 4.0

	for y in sz:
		var dy := (float(y) - center) / max_r
		for x in sz:
			var dx := (float(x) - center) / max_r
			var r := sqrt(dx * dx + dy * dy)
			var c := bg
			if r <= 1.0:
				# Subtle radial falloff
				var shade := 1.0 - r * 0.35
				c = Color(bg.r * shade, bg.g * shade, bg.b * shade, 1.0)

				# Subtle Cartesian tactical micro-grid
				var gx := absf(fmod(absf(dx * 8.0), 1.0))
				var gy := absf(fmod(absf(dy * 8.0), 1.0))
				if gx < 0.032 or gy < 0.032:
					c = c.lerp(grid_col, 0.42)

				# Core docking bay halo + concentric radar rings
				if absf(r - 0.088) < 0.011:
					c = c.lerp(rim_col, 0.78)
				for rr in [0.25, 0.50, 0.75]:
					if absf(r - rr) < 0.008:
						c = c.lerp(ring_col, 0.68)

				# 12 radial spokes
				var ang := atan2(dy, dx)
				var spoke := absf(sin(ang * 6.0))
				if spoke < 0.018 and r > 0.10:
					c = c.lerp(ring_col, 0.38)

				# Glowing outer perimeter rim
				if r > 0.968:
					c = c.lerp(rim_col, clampf((r - 0.968) / 0.032, 0.0, 1.0))
			img.set_pixel(x, y, c)

	return ImageTexture.create_from_image(img)


func _build_core_pedestal_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Dark obsidian hexagonal base
	var base_col := Color(0.08, 0.14, 0.24, 1.0)
	var rim_col := Color(0.14, 0.55, 0.72, 1.0)
	var r_bot := 1.55
	var r_top := 1.15
	var h := 0.72
	for i in 6:
		var a0 := float(i) * TAU / 6.0
		var a1 := float(i + 1) * TAU / 6.0
		var b0 := Vector3(cos(a0) * r_bot, 0.0, sin(a0) * r_bot)
		var b1 := Vector3(cos(a1) * r_bot, 0.0, sin(a1) * r_bot)
		var t0 := Vector3(cos(a0) * r_top, h, sin(a0) * r_top)
		var t1 := Vector3(cos(a1) * r_top, h, sin(a1) * r_top)
		var tc := Vector3(0.0, h + 0.12, 0.0)
		_add_tri(st, b0, b1, t1, base_col)
		_add_tri(st, b0, t1, t0, base_col)
		_add_tri(st, tc, t0, t1, rim_col)

	# Central glowing neon cyan octahedral crystal floating on top
	var cy := 1.15
	var cr := 0.65
	var ch := 0.95
	var top := Vector3(0.0, cy + ch, 0.0)
	var bot := Vector3(0.0, cy - ch * 0.55, 0.0)
	var pts: Array[Vector3] = [
		Vector3(cr, cy, 0.0),
		Vector3(0.0, cy, cr),
		Vector3(-cr, cy, 0.0),
		Vector3(0.0, cy, -cr),
	]
	var crys_top := Color(0.25, 0.95, 1.0, 1.0)
	var crys_bot := Color(0.10, 0.68, 0.85, 1.0)
	for i in 4:
		var p0 := pts[i]
		var p1 := pts[(i + 1) % 4]
		_add_tri(st, top, p1, p0, crys_top)
		_add_tri(st, bot, p0, p1, crys_bot)

	return st.commit()


func _build_dart_pyramid_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip := Vector3(0.95, 0.0, 0.0)
	var back_top := Vector3(-0.65, 0.42, 0.0)
	var back_left := Vector3(-0.65, -0.22, -0.52)
	var back_right := Vector3(-0.65, -0.22, 0.52)
	var col := Color.WHITE
	_add_tri(st, tip, back_top, back_left, col)
	_add_tri(st, tip, back_right, back_top, col)
	_add_tri(st, tip, back_left, back_right, col)
	_add_tri(st, back_top, back_right, back_left, col)
	return st.commit()


func _build_octahedron_mesh(radius: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.0, radius * 1.15, 0.0)
	var bot := Vector3(0.0, -radius * 1.15, 0.0)
	var ring: Array[Vector3] = [
		Vector3(radius, 0.0, 0.0),
		Vector3(0.0, 0.0, radius),
		Vector3(-radius, 0.0, 0.0),
		Vector3(0.0, 0.0, -radius),
	]
	for i in 4:
		var p0 := ring[i]
		var p1 := ring[(i + 1) % 4]
		_add_tri(st, top, p1, p0, Color.WHITE)
		_add_tri(st, bot, p0, p1, Color.WHITE)
	return st.commit()


func _build_boss_star_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Faceted star-octahedron crown for Warden Boss
	var r := 0.92
	var top := Vector3(0.0, 1.35, 0.0)
	var bot := Vector3(0.0, -1.05, 0.0)
	var ring: Array[Vector3] = []
	for i in 8:
		var ang := float(i) * TAU / 8.0
		var rr := r * (1.25 if i % 2 == 0 else 0.62)
		ring.append(Vector3(cos(ang) * rr, 0.0, sin(ang) * rr))
	for i in 8:
		var p0 := ring[i]
		var p1 := ring[(i + 1) % 8]
		_add_tri(st, top, p1, p0, Color.WHITE)
		_add_tri(st, bot, p0, p1, Color.WHITE)
	return st.commit()


func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a).normalized()
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(c)
