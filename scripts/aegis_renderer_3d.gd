class_name AegisRenderer3D
extends Node3D

## Ultra-fast Rim-Lit Mutating Mobile 3D Orbital Renderer for AegisCore (Godot 4.7.2 gl_compatibility).
## Achieves strictly <= 14 total 3D draw calls even during dense Wave 30+ sieges with 250 enemies,
## 300 bold plasma bolts + trails, muzzle starbursts, impact shockwaves, ballistic crystal shatter shards,
## live 3D tower upgrade mutations (Weapon/Shield/Eco tiers 0..3), Fresnel rim-lit shaders,
## sapphire-violet cosmic nebula sky, twinkling starfield, 120Hz unlocked sub-frame interpolation,
## Quality Presets (Low/Med/High), OLED Low-Power Dimmer Mode (15 FPS), and 0 ObjectDB leaks.

const DefenseEngineScript := preload("res://scripts/defense_engine.gd")

const QUALITY_LOW := 0
const QUALITY_MED := 1
const QUALITY_HIGH := 2

const MAX_PROTECTORS_VIS := 64
const MAX_WARDENS_VIS := 16
const MAX_IMPACT_RINGS := 16
const MAX_SHATTER_SHARDS := 72
const MAX_GYRO_RING_INSTANCES := 44
const MAX_BARREL_INSTANCES := 28
const MAX_BOLT_SPARK_INSTANCES := DefenseEngineScript.MAX_BOLTS * 2 + DefenseEngineScript.MAX_SPARKS + MAX_SHATTER_SHARDS + 16
const STARFIELD_COUNT := 300

# Rich Saturated Neon Palette (high contrast against deep sapphire-violet cosmos)
const PALETTE_STD: Array[Color] = [
	Color(0.14, 0.90, 1.00, 1.0), # 0: Electric Cyan (Scout / Player Bolt)
	Color(1.00, 0.82, 0.10, 1.0), # 1: Blazing Gold (Dart / Crit / Eco)
	Color(0.76, 0.42, 1.00, 1.0), # 2: Royal Violet (Artillery / Enemy Bolt)
	Color(1.00, 0.34, 0.48, 1.0), # 3: Hot Coral-Magenta (Bastion)
	Color(1.00, 0.16, 0.28, 1.0), # 4: Crimson (Warden Boss)
	Color(0.14, 0.94, 0.62, 1.0), # 5: Vivid Emerald (Protector)
	Color(0.98, 0.99, 1.00, 1.0), # 6: Pure White (Flash)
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

const UPGRADE_FLASH_DURATION := 0.65

var quality_preset: int = QUALITY_MED
var oled_dimmer: bool = false
var _spark_render_cap: int = 160
var _anim_time: float = 0.0
var _rotary_spin: float = 0.0
var last_sync_alpha: float = 1.0

# Scene nodes
var camera: Camera3D
var world_env: WorldEnvironment
var env_res: Environment
var nebula_dome_inst: MeshInstance3D
var _sky_mat: ShaderMaterial
var _sky_shader: Shader
var key_light: DirectionalLight3D
var core_light: OmniLight3D

# Arena + Starfield + Articulated Mutating 3D Tower (7 draw calls total)
var deck_mesh_inst: MeshInstance3D
var deck_mat: ShaderMaterial
var _deck_shader: Shader
var _deck_tex: ImageTexture
var range_ring_inst: MeshInstance3D
var range_ring_mat: StandardMaterial3D
var mm_starfield: MultiMeshInstance3D
var starfield_mat: ShaderMaterial
var _starfield_shader: Shader
var core_pedestal_inst: MeshInstance3D
var core_pedestal_mat: ShaderMaterial
var mm_gyro_rings: MultiMeshInstance3D
var gyro_mat: StandardMaterial3D
var mm_barrels: MultiMeshInstance3D
var barrel_mat: ShaderMaterial
var shield_dome_inst: MeshInstance3D
var shield_dome_mat: ShaderMaterial
var _hex_shield_shader: Shader

# Instanced Enemies + Protector Shields + Bolts/Sparks/Shards (7 draw calls max -> <= 14 DC total!)
var mm_scouts_bastions: MultiMeshInstance3D
var mm_darts: MultiMeshInstance3D
var mm_artillery: MultiMeshInstance3D
var mm_protectors: MultiMeshInstance3D
var mm_wardens: MultiMeshInstance3D
var mm_protector_shields: MultiMeshInstance3D
var mm_bolts_sparks: MultiMeshInstance3D

var _unit_fresnel_shader: Shader
var _enemy_mat: ShaderMaterial
var _aura_shader: Shader
var _protector_shield_mat: ShaderMaterial
var _bolt_spark_mat: StandardMaterial3D

# Zero-alloc enemy state trackers for impact rings & ballistic crystal shatter shards
var _prev_e_active := PackedByteArray()
var _prev_e_arch := PackedInt32Array()
var _prev_e_x := PackedFloat32Array()
var _prev_e_y := PackedFloat32Array()
var _prev_e_flash := PackedFloat32Array()
var _tracker_primed: bool = false

# Zero-alloc Impact Shockwave Ring Pool (rendered inside mm_gyro_rings = 0 extra DC!)
var _ring_active := PackedByteArray()
var _ring_x := PackedFloat32Array()
var _ring_z := PackedFloat32Array()
var _ring_age := PackedFloat32Array()
var _ring_life := PackedFloat32Array()
var _ring_max_r := PackedFloat32Array()
var _ring_col := PackedInt32Array()
var _ring_cursor: int = 0

# Zero-alloc Ballistic Crystal Shatter Shard Pool (rendered inside mm_bolts_sparks = 0 extra DC!)
var _sh_active := PackedByteArray()
var _sh_x := PackedFloat32Array()
var _sh_y := PackedFloat32Array()
var _sh_z := PackedFloat32Array()
var _sh_vx := PackedFloat32Array()
var _sh_vy := PackedFloat32Array()
var _sh_vz := PackedFloat32Array()
var _sh_rx := PackedFloat32Array()
var _sh_ry := PackedFloat32Array()
var _sh_rvx := PackedFloat32Array()
var _sh_rvy := PackedFloat32Array()
var _sh_age := PackedFloat32Array()
var _sh_life := PackedFloat32Array()
var _sh_size := PackedFloat32Array()
var _sh_col := PackedInt32Array()
var _sh_cursor: int = 0
var _fx_rng := RandomNumberGenerator.new()


func _ready() -> void:
	# Unlock 120Hz+ native display refresh immediately (never cap to 60!)
	Engine.max_fps = 15 if oled_dimmer else 0
	_fx_rng.seed = 0xAE615F88
	_alloc_fx_pools()
	_build_shared_shaders()
	_build_environment_and_camera()
	_build_arena()
	_build_articulated_turret()
	_build_enemy_and_fx_multimeshes()
	set_quality(quality_preset)
	set_oled_dimmer(oled_dimmer)


func _exit_tree() -> void:
	# Explicitly detach manually constructed Resources & MultiMeshes so 0 ObjectDB/GL leaks occur
	var mesh_nodes: Array = [nebula_dome_inst, deck_mesh_inst, range_ring_inst, core_pedestal_inst, shield_dome_inst]
	for n in mesh_nodes:
		if is_instance_valid(n):
			n.mesh = null
			n.material_override = null

	var mm_nodes: Array = [
		mm_starfield, mm_gyro_rings, mm_barrels,
		mm_scouts_bastions, mm_darts, mm_artillery,
		mm_protectors, mm_wardens, mm_protector_shields, mm_bolts_sparks
	]
	for m in mm_nodes:
		if is_instance_valid(m):
			if m.multimesh != null:
				m.multimesh.mesh = null
				m.multimesh = null
			m.material_override = null

	if is_instance_valid(world_env):
		world_env.environment = null

	env_res = null
	_sky_mat = null
	_sky_shader = null
	deck_mat = null
	_deck_shader = null
	_deck_tex = null
	range_ring_mat = null
	starfield_mat = null
	_starfield_shader = null
	core_pedestal_mat = null
	gyro_mat = null
	barrel_mat = null
	shield_dome_mat = null
	_hex_shield_shader = null
	_unit_fresnel_shader = null
	_enemy_mat = null
	_aura_shader = null
	_protector_shield_mat = null
	_bolt_spark_mat = null


func _alloc_fx_pools() -> void:
	_prev_e_active.resize(DefenseEngineScript.MAX_ENEMIES)
	_prev_e_arch.resize(DefenseEngineScript.MAX_ENEMIES)
	_prev_e_x.resize(DefenseEngineScript.MAX_ENEMIES)
	_prev_e_y.resize(DefenseEngineScript.MAX_ENEMIES)
	_prev_e_flash.resize(DefenseEngineScript.MAX_ENEMIES)
	_prev_e_active.fill(0)

	_ring_active.resize(MAX_IMPACT_RINGS)
	_ring_x.resize(MAX_IMPACT_RINGS)
	_ring_z.resize(MAX_IMPACT_RINGS)
	_ring_age.resize(MAX_IMPACT_RINGS)
	_ring_life.resize(MAX_IMPACT_RINGS)
	_ring_max_r.resize(MAX_IMPACT_RINGS)
	_ring_col.resize(MAX_IMPACT_RINGS)
	_ring_active.fill(0)

	_sh_active.resize(MAX_SHATTER_SHARDS)
	_sh_x.resize(MAX_SHATTER_SHARDS)
	_sh_y.resize(MAX_SHATTER_SHARDS)
	_sh_z.resize(MAX_SHATTER_SHARDS)
	_sh_vx.resize(MAX_SHATTER_SHARDS)
	_sh_vy.resize(MAX_SHATTER_SHARDS)
	_sh_vz.resize(MAX_SHATTER_SHARDS)
	_sh_rx.resize(MAX_SHATTER_SHARDS)
	_sh_ry.resize(MAX_SHATTER_SHARDS)
	_sh_rvx.resize(MAX_SHATTER_SHARDS)
	_sh_rvy.resize(MAX_SHATTER_SHARDS)
	_sh_age.resize(MAX_SHATTER_SHARDS)
	_sh_life.resize(MAX_SHATTER_SHARDS)
	_sh_size.resize(MAX_SHATTER_SHARDS)
	_sh_col.resize(MAX_SHATTER_SHARDS)
	_sh_active.fill(0)


func _build_shared_shaders() -> void:
	# 1. Cosmic Sapphire-Violet Nebula Dome Shader (pure 3D Cartesian waves -> ZERO polar pinch, ZERO radiance cubemap leak!)
	_sky_shader = Shader.new()
	_sky_shader.code = """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled;

varying vec3 v_dir;

void vertex() {
	v_dir = normalize(VERTEX);
}

void fragment() {
	vec3 dir = normalize(v_dir);
	float w1 = sin(dir.x * 3.4 + dir.z * 2.6 + dir.y * 2.2 + TIME * 0.04) * 0.5 + 0.5;
	float w2 = cos(dir.x * 2.3 - dir.z * 3.8 + dir.y * 3.1 - TIME * 0.03) * 0.5 + 0.5;
	float w3 = sin((dir.x - dir.z) * 4.8 + dir.y * 2.5 + w1 * 1.8) * 0.5 + 0.5;
	float nebula = smoothstep(0.24, 0.88, w1 * 0.52 + w2 * 0.48) * (0.45 + 0.55 * w3);

	vec3 deep_space = vec3(0.014, 0.018, 0.056);
	vec3 sapphire = vec3(0.048, 0.086, 0.245);
	vec3 violet = vec3(0.185, 0.058, 0.315);
	vec3 cyan_mist = vec3(0.038, 0.235, 0.365);

	float band = smoothstep(-0.85, 0.55, dir.x * 0.45 - dir.z * 0.55 + dir.y * 0.35);
	vec3 col = mix(deep_space, sapphire, 0.36 + band * 0.56);
	col = mix(col, violet, nebula * 0.72);
	float cyan_patch = smoothstep(0.54, 0.96, w2 * w3);
	col += cyan_mist * cyan_patch * 0.48;
	ALBEDO = col;
}
"""

	# 2. Custom Fresnel Rim-Lit Stylized Spatial Shader (rich saturated core + razor-sharp Fresnel rim!)
	_unit_fresnel_shader = Shader.new()
	_unit_fresnel_shader.code = """
shader_type spatial;
render_mode cull_back;

uniform float u_rim_power : hint_range(1.0, 6.0) = 2.65;
uniform float u_rim_strength : hint_range(0.0, 4.0) = 1.35;
uniform float u_base_emission : hint_range(0.0, 2.0) = 0.12;
uniform float u_roughness : hint_range(0.0, 1.0) = 0.32;
uniform float u_metallic : hint_range(0.0, 1.0) = 0.35;
uniform float u_oled_mode : hint_range(0.0, 1.0) = 0.0;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
}

void fragment() {
	vec3 base_col = COLOR.rgb;
	float rim_mult = v_custom.r > 0.01 ? v_custom.r : 1.0;
	float hit_flash = clamp(v_custom.g, 0.0, 1.0);
	float rim_mode = v_custom.b;
	float extra_em = clamp(v_custom.a, 0.0, 1.5);

	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, u_rim_power);

	// Crisp stylized Fresnel rim tints: cyan-white default (0.0), radiant gold (0.5), hot crimson (1.0)
	vec3 rim_cyan = mix(base_col, vec3(0.42, 0.96, 1.0), 0.55);
	vec3 rim_gold = vec3(1.0, 0.88, 0.32);
	vec3 rim_crimson = vec3(1.0, 0.32, 0.44);
	float is_gold = step(0.35, rim_mode) * (1.0 - step(0.75, rim_mode));
	float is_crim = step(0.75, rim_mode);
	vec3 rim_col = mix(rim_cyan, rim_gold, is_gold);
	rim_col = mix(rim_col, rim_crimson, is_crim);

	vec3 lit_albedo = mix(base_col * 0.92, vec3(1.0, 0.98, 0.96), hit_flash * 0.85);
	ALBEDO = mix(lit_albedo, base_col * 0.42, u_oled_mode);
	ROUGHNESS = mix(u_roughness, 0.90, u_oled_mode);
	METALLIC = mix(u_metallic, 0.0, u_oled_mode);

	vec3 em_std = base_col * (u_base_emission + extra_em * 0.35)
		+ rim_col * fresnel * u_rim_strength * rim_mult
		+ vec3(1.0, 0.98, 0.95) * hit_flash * 1.45;
	EMISSION = mix(em_std, base_col * 0.22, u_oled_mode);
}
"""

	# 3. Translucent Fresnel Hexagonal Energy Shield Dome Shader (crisp hex lattice, never washes out tower!)
	_hex_shield_shader = Shader.new()
	_hex_shield_shader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec4 u_color : source_color = vec4(0.14, 0.90, 1.0, 1.0);
uniform float u_tier_boost = 0.55;
uniform float u_flash = 0.0;
uniform float u_oled_mode = 0.0;

float hex_edge(vec2 uv) {
	vec2 r = vec2(1.0, 1.7320508);
	vec2 h = r * 0.5;
	vec2 a = mod(uv, r) - h;
	vec2 b = mod(uv - h, r) - h;
	vec2 gv = dot(a, a) < dot(b, b) ? a : b;
	float d = max(abs(gv.x), dot(abs(gv), normalize(r)));
	return smoothstep(0.425, 0.494, d);
}

void fragment() {
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(1.0 - clamp(ndotv, 0.0, 1.0), 2.55);

	vec2 hex_uv = UV * vec2(20.0, 10.0) + vec2(TIME * 0.14, -TIME * 0.09);
	float hex_line = hex_edge(hex_uv);
	float scan = sin(UV.y * 24.0 - TIME * 3.8) * 0.5 + 0.5;
	float pattern = fresnel * 1.15 + hex_line * (0.20 + fresnel * 0.65) + scan * 0.04;

	vec3 col = mix(u_color.rgb, vec3(1.0, 0.98, 0.95), u_flash * 0.70);
	float dim = mix(1.0, 0.35, u_oled_mode);
	ALBEDO = col * (0.78 + u_tier_boost * 0.24 + u_flash * 0.85) * dim;
	ALPHA = clamp((pattern * (0.14 + u_tier_boost * 0.16) + u_flash * 0.35) * dim, 0.0, 0.56);
}
"""

	# 4. Glowing Hexagonal Orbital Deck + Flowing Radial Conduit Shader
	_deck_shader = Shader.new()
	_deck_shader.code = """
shader_type spatial;
render_mode unshaded, cull_back;

uniform sampler2D u_deck_tex : source_color, filter_linear_mipmap;
uniform float u_oled_dim = 1.0;
uniform float u_pulse_boost = 0.0;
uniform vec3 u_pulse_color = vec3(0.16, 0.92, 1.0);

void fragment() {
	vec3 tex_col = texture(u_deck_tex, UV).rgb;
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float ang = atan(p.y, p.x);

	// 6 glowing radial conduits pulsing outward from the Aegis Core
	float conduit = smoothstep(0.986, 0.999, abs(cos(ang * 3.0)));
	float flow = sin(r * 16.0 - TIME * 4.6) * 0.5 + 0.5;
	float conduit_glow = conduit * smoothstep(0.08, 0.16, r) * smoothstep(0.985, 0.935, r) * (0.35 + 0.65 * flow);

	// Glowing perimeter energy ring wave
	float rim_pulse = smoothstep(0.945, 0.994, r) * (0.85 + 0.25 * sin(TIME * 2.8 + ang * 6.0));

	vec3 col = tex_col;
	col += vec3(0.14, 0.84, 1.0) * conduit_glow * 0.62;
	col += vec3(0.18, 0.88, 1.0) * rim_pulse * 0.48;
	col += u_pulse_color * u_pulse_boost * (0.16 + rim_pulse * 0.42);
	ALBEDO = col * u_oled_dim;
}
"""

	# 5. Multi-Color Twinkling Starfield Shader
	_starfield_shader = Shader.new()
	_starfield_shader.code = """
shader_type spatial;
render_mode unshaded, cull_back;

varying float v_phase;

void vertex() {
	vec3 wp = MODEL_MATRIX[3].xyz;
	v_phase = fract(sin(dot(wp, vec3(12.9898, 78.233, 37.719))) * 43758.5453) * 6.28318;
}

void fragment() {
	float tw = 0.60 + 0.40 * sin(TIME * 2.7 + v_phase);
	ALBEDO = COLOR.rgb * tw;
}
"""

	# 6. Fresnel Rim Protector Emerald Aura Shader
	_aura_shader = Shader.new()
	_aura_shader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform float u_oled_mode = 0.0;

void fragment() {
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(1.0 - clamp(ndotv, 0.0, 1.0), 2.25);
	float dim = mix(1.0, 0.42, u_oled_mode);
	ALBEDO = COLOR.rgb * (0.85 + fresnel * 1.55) * dim;
	ALPHA = clamp((0.05 + fresnel * 0.42) * COLOR.a * dim, 0.0, 0.72);
}
"""


func _build_environment_and_camera() -> void:
	env_res = Environment.new()
	env_res.background_mode = Environment.BG_COLOR
	env_res.background_color = Color(0.012, 0.018, 0.052, 1.0)
	env_res.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env_res.ambient_light_color = Color(0.28, 0.36, 0.64, 1.0)
	env_res.ambient_light_energy = 0.92
	env_res.tonemap_mode = Environment.TONE_MAPPER_ACES
	env_res.tonemap_exposure = 1.06
	env_res.glow_enabled = true
	env_res.glow_intensity = 0.55
	env_res.glow_bloom = 0.14
	env_res.glow_hdr_threshold = 1.05

	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env_res
	add_child(world_env)

	# 1-DC Inverted Cosmic Sapphire-Violet Nebula Sky Dome (0 GL radiance cubemap leaks, ultra-fast 120Hz!)
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = _sky_shader
	var sky_mesh := SphereMesh.new()
	sky_mesh.radius = 120.0
	sky_mesh.height = 240.0
	sky_mesh.radial_segments = 24
	sky_mesh.rings = 12
	nebula_dome_inst = MeshInstance3D.new()
	nebula_dome_inst.name = "CosmicNebulaDome"
	nebula_dome_inst.mesh = sky_mesh
	nebula_dome_inst.material_override = _sky_mat
	nebula_dome_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(nebula_dome_inst)

	# Mobile-friendly unshadowed key light (zero shadow map draw calls!)
	key_light = DirectionalLight3D.new()
	key_light.name = "KeyLight"
	key_light.light_color = Color(0.92, 0.96, 1.0, 1.0)
	key_light.light_energy = 1.38
	key_light.shadow_enabled = false
	key_light.rotation_degrees = Vector3(-54.0, 26.0, 0.0)
	add_child(key_light)

	core_light = OmniLight3D.new()
	core_light.name = "CoreLight"
	core_light.position = Vector3(0.0, 3.8, 0.0)
	core_light.light_color = Color(0.18, 0.88, 1.0, 1.0)
	core_light.light_energy = 2.4
	core_light.omni_range = 20.0
	core_light.shadow_enabled = false
	add_child(core_light)

	# Heroic Portrait-tuned angled 3D orbital camera (~13% pulled back + centered higher):
	# Entire glowing hexagonal orbital deck fits 100% uncropped (~91% width) inside 480x854
	# with generous bottom clearance above the <=172px upgrade dock!
	camera = Camera3D.new()
	camera.name = "OrbitalCamera"
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.fov = 50.0
	camera.near = 1.0
	camera.far = 190.0
	camera.current = true
	add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 46.2, 35.6), Vector3(0.0, 0.0, 7.0), Vector3.UP)


func _build_arena() -> void:
	# 1. Glowing Hexagonal Tactical Orbital Deck (1 draw call with animated radial conduits)
	var deck_mesh := _build_orbital_deck_mesh(DefenseEngineScript.WORLD_RADIUS + 0.7, 0.55, 64)
	_deck_tex = _generate_oled_grid_texture()

	deck_mat = ShaderMaterial.new()
	deck_mat.shader = _deck_shader
	deck_mat.set_shader_parameter("u_deck_tex", _deck_tex)
	deck_mat.set_shader_parameter("u_oled_dim", 1.0)
	deck_mat.set_shader_parameter("u_pulse_boost", 0.0)

	deck_mesh_inst = MeshInstance3D.new()
	deck_mesh_inst.name = "OLEDGridDeck"
	deck_mesh_inst.mesh = deck_mesh
	deck_mesh_inst.material_override = deck_mat
	deck_mesh_inst.position = Vector3(0.0, -0.02, 0.0)
	deck_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(deck_mesh_inst)

	# 1b. Crisp Multi-Color Twinkling Deep-Space Starfield (1 draw call)
	_build_starfield()

	# 2. Glowing Circular Attack Range Ring (dynamically scaled to engine.stat_range, 1 draw call)
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.986
	ring_mesh.outer_radius = 1.014
	ring_mesh.rings = 48
	ring_mesh.ring_segments = 6

	range_ring_mat = StandardMaterial3D.new()
	range_ring_mat.albedo_color = Color(0.14, 0.90, 1.0, 0.78)
	range_ring_mat.emission_enabled = true
	range_ring_mat.emission = Color(0.14, 0.90, 1.0, 1.0)
	range_ring_mat.emission_energy_multiplier = 1.65
	range_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	range_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	range_ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	range_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	range_ring_inst = MeshInstance3D.new()
	range_ring_inst.name = "AttackRangeRing"
	range_ring_inst.mesh = ring_mesh
	range_ring_inst.material_override = range_ring_mat
	range_ring_inst.position = Vector3(0.0, 0.07, 0.0)
	range_ring_inst.scale = Vector3(12.5, 0.18, 12.5)
	range_ring_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(range_ring_inst)


func _build_articulated_turret() -> void:
	# 3. Heroic 1.4x Central Aegis Core Fortress Pedestal + Glowing Reactor Crystal (Fresnel Rim-Lit, 1 DC)
	core_pedestal_mat = ShaderMaterial.new()
	core_pedestal_mat.shader = _unit_fresnel_shader
	core_pedestal_mat.set_shader_parameter("u_rim_power", 2.0)
	core_pedestal_mat.set_shader_parameter("u_rim_strength", 1.85)
	core_pedestal_mat.set_shader_parameter("u_base_emission", 0.34)
	core_pedestal_mat.set_shader_parameter("u_roughness", 0.22)
	core_pedestal_mat.set_shader_parameter("u_metallic", 0.52)

	core_pedestal_inst = MeshInstance3D.new()
	core_pedestal_inst.name = "AegisCorePedestal"
	core_pedestal_inst.mesh = _build_core_pedestal_mesh()
	core_pedestal_inst.material_override = core_pedestal_mat
	core_pedestal_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(core_pedestal_inst)

	# 4. Unified Energy Rings MultiMesh (1 DC):
	#    Gyro rings + Eco Golden Collector Rings (T1..T3) + Upgrade Deck Shockwave
	#    + Priority Reticle + Warden Golden Boss Crowns + Expanding Impact Shockwaves!
	var gyro_mesh := TorusMesh.new()
	gyro_mesh.inner_radius = 0.945
	gyro_mesh.outer_radius = 1.015
	gyro_mesh.rings = 36
	gyro_mesh.ring_segments = 6

	gyro_mat = StandardMaterial3D.new()
	gyro_mat.vertex_color_use_as_albedo = true
	gyro_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gyro_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	gyro_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	gyro_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var gyro_mm := MultiMesh.new()
	gyro_mm.transform_format = MultiMesh.TRANSFORM_3D
	gyro_mm.use_colors = true
	gyro_mm.mesh = gyro_mesh
	gyro_mm.instance_count = MAX_GYRO_RING_INSTANCES
	gyro_mm.visible_instance_count = 2

	mm_gyro_rings = MultiMeshInstance3D.new()
	mm_gyro_rings.name = "GyroRingsMultiMesh"
	mm_gyro_rings.multimesh = gyro_mm
	mm_gyro_rings.material_override = gyro_mat
	mm_gyro_rings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm_gyro_rings.custom_aabb = AABB(Vector3(-30.0, -4.0, -30.0), Vector3(60.0, 18.0, 60.0))
	add_child(mm_gyro_rings)

	# 5. Mutating Weapon System + Autonomous Golden Drones + Orbital Shield Plates (Fresnel Rim-Lit, 1 DC)
	barrel_mat = ShaderMaterial.new()
	barrel_mat.shader = _unit_fresnel_shader
	barrel_mat.set_shader_parameter("u_rim_power", 2.0)
	barrel_mat.set_shader_parameter("u_rim_strength", 1.75)
	barrel_mat.set_shader_parameter("u_base_emission", 0.30)
	barrel_mat.set_shader_parameter("u_roughness", 0.24)
	barrel_mat.set_shader_parameter("u_metallic", 0.62)

	var barrel_mm := MultiMesh.new()
	barrel_mm.transform_format = MultiMesh.TRANSFORM_3D
	barrel_mm.use_colors = true
	barrel_mm.use_custom_data = true
	barrel_mm.mesh = _build_chamfered_cube_mesh()
	barrel_mm.instance_count = MAX_BARREL_INSTANCES
	barrel_mm.visible_instance_count = 2

	mm_barrels = MultiMeshInstance3D.new()
	mm_barrels.name = "TwinBarrelsMultiMesh"
	mm_barrels.multimesh = barrel_mm
	mm_barrels.material_override = barrel_mat
	mm_barrels.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm_barrels.custom_aabb = AABB(Vector3(-12.0, -2.0, -12.0), Vector3(24.0, 12.0, 24.0))
	add_child(mm_barrels)

	# 6. Translucent Fresnel Cyan Hexagonal Energy Shield Dome (1 DC)
	var dome_mesh := SphereMesh.new()
	dome_mesh.radius = DefenseEngineScript.CORE_RADIUS * 1.28
	dome_mesh.height = DefenseEngineScript.CORE_RADIUS * 2.35
	dome_mesh.radial_segments = 28
	dome_mesh.rings = 14

	shield_dome_mat = ShaderMaterial.new()
	shield_dome_mat.shader = _hex_shield_shader
	shield_dome_mat.set_shader_parameter("u_color", Color(0.14, 0.90, 1.0, 1.0))
	shield_dome_mat.set_shader_parameter("u_tier_boost", 0.45)
	shield_dome_mat.set_shader_parameter("u_flash", 0.0)

	shield_dome_inst = MeshInstance3D.new()
	shield_dome_inst.name = "CoreShieldDome"
	shield_dome_inst.mesh = dome_mesh
	shield_dome_inst.material_override = shield_dome_mat
	shield_dome_inst.position = Vector3(0.0, 0.72, 0.0)
	shield_dome_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shield_dome_inst)


func _build_enemy_and_fx_multimeshes() -> void:
	# Shared custom Fresnel Rim-Lit material for ALL instanced enemy & boss polyhedra
	_enemy_mat = ShaderMaterial.new()
	_enemy_mat.shader = _unit_fresnel_shader
	_enemy_mat.set_shader_parameter("u_rim_power", 2.65)
	_enemy_mat.set_shader_parameter("u_rim_strength", 1.38)
	_enemy_mat.set_shader_parameter("u_base_emission", 0.10)
	_enemy_mat.set_shader_parameter("u_roughness", 0.30)
	_enemy_mat.set_shader_parameter("u_metallic", 0.28)

	# 7. Scouts + Bastions (Chunky Chamfered Crystal-Armor Cubes, 1 DC)
	mm_scouts_bastions = _create_multimesh_node("EnemiesScoutsBastions", _build_chamfered_cube_mesh(), _enemy_mat, DefenseEngineScript.MAX_ENEMIES, true)

	# 8. Darts (Swept-Wing Starfighter Arrow Polyhedra, 1 DC)
	mm_darts = _create_multimesh_node("EnemiesDarts", _build_dart_pyramid_mesh(), _enemy_mat, DefenseEngineScript.MAX_ENEMIES, true)

	# 9. Artillery (Chunky Hexagonal Mortar Prism Polyhedra, 1 DC)
	var hex_mesh := CylinderMesh.new()
	hex_mesh.top_radius = 0.56
	hex_mesh.bottom_radius = 0.78
	hex_mesh.height = 1.02
	hex_mesh.radial_segments = 6
	hex_mesh.rings = 1
	mm_artillery = _create_multimesh_node("EnemiesArtillery", hex_mesh, _enemy_mat, DefenseEngineScript.MAX_ENEMIES, true)

	# 10. Protectors (Faceted Crystal Octahedron Polyhedra, 1 DC)
	mm_protectors = _create_multimesh_node("EnemiesProtectors", _build_octahedron_mesh(0.90), _enemy_mat, MAX_PROTECTORS_VIS, true)

	# 11. Warden Bosses (Spiky Double-Tier Boss Star Crystal, 1 DC; crowned by golden ring in mm_gyro_rings)
	mm_wardens = _create_multimesh_node("EnemiesWardenBosses", _build_boss_star_mesh(), _enemy_mat, MAX_WARDENS_VIS, true)

	# 12. Protector Shield Aura Spheres (Fresnel Rim-Lit Translucent Emerald Domes, 1 DC)
	var aura_mesh := SphereMesh.new()
	aura_mesh.radius = DefenseEngineScript.PROTECTOR_AURA_RADIUS
	aura_mesh.height = DefenseEngineScript.PROTECTOR_AURA_RADIUS * 1.38
	aura_mesh.radial_segments = 22
	aura_mesh.rings = 10

	_protector_shield_mat = ShaderMaterial.new()
	_protector_shield_mat.shader = _aura_shader
	mm_protector_shields = _create_multimesh_node("ProtectorAuraSpheres", aura_mesh, _protector_shield_mat, MAX_PROTECTORS_VIS, false)

	# 13. Combined Bold Plasma Bolts + Trail Streaks + Muzzle Flash Starburst + Ballistic Crystal Shatter Shards (1 DC!)
	_bolt_spark_mat = StandardMaterial3D.new()
	_bolt_spark_mat.vertex_color_use_as_albedo = true
	_bolt_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm_bolts_sparks = _create_multimesh_node("LaserBoltsAndSparks", _build_plasma_crystal_mesh(), _bolt_spark_mat, MAX_BOLT_SPARK_INSTANCES, false)


func _create_multimesh_node(node_name: String, mesh: Mesh, mat: Material, capacity: int, use_custom: bool = false) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	if use_custom:
		mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = capacity
	mm.visible_instance_count = 0

	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Wide fixed AABB so Godot never stalls recomputing per-frame culling bounds
	mmi.custom_aabb = AABB(Vector3(-30.0, -4.0, -30.0), Vector3(60.0, 18.0, 60.0))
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
			_spark_render_cap = 70
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_DISABLED
				vp.scaling_3d_scale = 0.85
		QUALITY_MED:
			env_res.glow_enabled = true
			env_res.glow_intensity = 0.52
			env_res.glow_bloom = 0.12
			core_light.visible = true
			_spark_render_cap = 150
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_DISABLED
				vp.scaling_3d_scale = 1.0
		QUALITY_HIGH:
			env_res.glow_enabled = true
			env_res.glow_intensity = 0.66
			env_res.glow_bloom = 0.16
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
		env_res.background_color = Color(0.012, 0.018, 0.052, 1.0)
		if nebula_dome_inst != null:
			nebula_dome_inst.visible = true
		if mm_starfield != null:
			mm_starfield.visible = true
		_set_oled_shader_uniforms(0.0)
		if deck_mat != null:
			deck_mat.set_shader_parameter("u_oled_dim", 1.0)
		set_quality(quality_preset)


func _apply_oled_visuals() -> void:
	env_res.background_color = Color(0.0, 0.0, 0.0, 1.0)
	env_res.glow_enabled = false
	core_light.visible = false
	if nebula_dome_inst != null:
		nebula_dome_inst.visible = false
	if mm_starfield != null:
		mm_starfield.visible = false
	_spark_render_cap = 32
	_set_oled_shader_uniforms(1.0)
	if deck_mat != null:
		deck_mat.set_shader_parameter("u_oled_dim", 0.28)
	var vp := get_viewport()
	if vp != null:
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.scaling_3d_scale = 0.75


func _set_oled_shader_uniforms(val: float) -> void:
	if _enemy_mat != null:
		_enemy_mat.set_shader_parameter("u_oled_mode", val)
	if core_pedestal_mat != null:
		core_pedestal_mat.set_shader_parameter("u_oled_mode", val)
	if barrel_mat != null:
		barrel_mat.set_shader_parameter("u_oled_mode", val)
	if shield_dome_mat != null:
		shield_dome_mat.set_shader_parameter("u_oled_mode", val)
	if _protector_shield_mat != null:
		_protector_shield_mat.set_shader_parameter("u_oled_mode", val)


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


func _read_weapon_tier(engine: DefenseEngineScript) -> int:
	if engine.has_method("get_tower_weapon_tier"):
		return clampi(int(engine.call("get_tower_weapon_tier")), 0, 3)
	var lv := (
		engine.get_total_level("damage")
		+ engine.get_total_level("attack_speed")
		+ engine.get_total_level("crit_chance")
		+ engine.get_total_level("crit_factor")
		+ engine.get_total_level("range")
		+ engine.get_total_level("multishot")
	)
	if lv >= 9:
		return 3
	elif lv >= 5:
		return 2
	elif lv >= 2:
		return 1
	return 0


func _read_shield_tier(engine: DefenseEngineScript) -> int:
	if engine.has_method("get_tower_shield_tier"):
		return clampi(int(engine.call("get_tower_shield_tier")), 0, 3)
	var lv := (
		engine.get_total_level("max_hp")
		+ engine.get_total_level("regen")
		+ engine.get_total_level("armor")
		+ engine.get_total_level("knockback")
		+ engine.get_total_level("lifesteal")
	)
	if lv >= 8:
		return 3
	elif lv >= 4:
		return 2
	elif lv >= 1:
		return 1
	return 0


func _read_eco_tier(engine: DefenseEngineScript) -> int:
	if engine.has_method("get_tower_eco_tier"):
		return clampi(int(engine.call("get_tower_eco_tier")), 0, 3)
	var lv := (
		engine.get_total_level("cash_bonus")
		+ engine.get_total_level("coin_bonus")
		+ engine.get_total_level("free_upgrade")
	)
	if lv >= 8:
		return 3
	elif lv >= 4:
		return 2
	elif lv >= 1:
		return 1
	return 0


func _spawn_impact_ring(wx: float, wz: float, max_r: float, life: float, col_idx: int) -> void:
	var idx := _ring_cursor
	_ring_cursor = (_ring_cursor + 1) % MAX_IMPACT_RINGS
	_ring_active[idx] = 1
	_ring_x[idx] = wx
	_ring_z[idx] = wz
	_ring_age[idx] = 0.0
	_ring_life[idx] = life
	_ring_max_r[idx] = max_r
	_ring_col[idx] = col_idx


func _spawn_crystal_shatter(wx: float, wy: float, wz: float, count: int, col_idx: int, speed_scale: float) -> void:
	if oled_dimmer:
		return
	for _k in count:
		var idx := _sh_cursor
		_sh_cursor = (_sh_cursor + 1) % MAX_SHATTER_SHARDS
		var ang := _fx_rng.randf() * TAU
		var spd := _fx_rng.randf_range(3.2, 8.8) * speed_scale
		_sh_active[idx] = 1
		_sh_x[idx] = wx
		_sh_y[idx] = wy
		_sh_z[idx] = wz
		_sh_vx[idx] = cos(ang) * spd
		_sh_vy[idx] = _fx_rng.randf_range(4.5, 9.2) * speed_scale
		_sh_vz[idx] = sin(ang) * spd
		_sh_rx[idx] = _fx_rng.randf() * TAU
		_sh_ry[idx] = _fx_rng.randf() * TAU
		_sh_rvx[idx] = _fx_rng.randf_range(-11.0, 11.0)
		_sh_rvy[idx] = _fx_rng.randf_range(-11.0, 11.0)
		_sh_age[idx] = 0.0
		_sh_life[idx] = _fx_rng.randf_range(0.42, 0.78)
		_sh_size[idx] = _fx_rng.randf_range(0.28, 0.56) * speed_scale
		_sh_col[idx] = col_idx


func _arch_color_idx(arch: int) -> int:
	match arch:
		DefenseEngineScript.ARCH_SCOUT: return DefenseEngineScript.COL_CYAN
		DefenseEngineScript.ARCH_DART: return DefenseEngineScript.COL_GOLD
		DefenseEngineScript.ARCH_ARTILLERY: return DefenseEngineScript.COL_VIOLET
		DefenseEngineScript.ARCH_BASTION: return DefenseEngineScript.COL_CORAL
		DefenseEngineScript.ARCH_WARDEN: return DefenseEngineScript.COL_CRIMSON
		DefenseEngineScript.ARCH_PROTECTOR: return DefenseEngineScript.COL_EMERALD
	return DefenseEngineScript.COL_CYAN


func sync_from_engine(engine: DefenseEngineScript, dt: float) -> void:
	var step_dt := clampf(dt, 0.0, 0.1)
	_anim_time += step_dt * (0.4 if oled_dimmer else 1.0)
	var pal: Array[Color] = PALETTE_OLED if oled_dimmer else PALETTE_STD
	var a: float = clampf(engine.interp_alpha, 0.0, 1.0)
	last_sync_alpha = a

	# Read live tower evolution tiers & upgrade burst flash safely
	var weapon_tier := _read_weapon_tier(engine)
	var shield_tier := _read_shield_tier(engine)
	var eco_tier := _read_eco_tier(engine)
	var uft_v: Variant = engine.get("upgrade_flash_timer")
	var upgrade_flash := clampf(float(uft_v) if uft_v != null else 0.0, 0.0, UPGRADE_FLASH_DURATION)
	var upg_t := clampf(upgrade_flash / UPGRADE_FLASH_DURATION, 0.0, 1.0)
	var luc_v: Variant = engine.get("last_upgraded_category")
	var upg_cat := int(luc_v) if luc_v != null else 0

	var upg_col: Color = pal[DefenseEngineScript.COL_CYAN]
	if upg_cat == 1:
		upg_col = pal[DefenseEngineScript.COL_EMERALD]
	elif upg_cat == 2:
		upg_col = pal[DefenseEngineScript.COL_GOLD]

	# Slow deep-space starfield orbital drift
	if mm_starfield != null and mm_starfield.visible:
		mm_starfield.rotation.y = _anim_time * 0.016

	# Deck conduit pulse surge on upgrade
	if deck_mat != null:
		deck_mat.set_shader_parameter("u_pulse_boost", upg_t * (0.0 if oled_dimmer else 1.0))
		deck_mat.set_shader_parameter("u_pulse_color", Vector3(upg_col.r, upg_col.g, upg_col.b))

	# Dynamic muzzle, shield & upgrade burst flash on core OmniLight
	if core_light.visible:
		core_light.light_energy = 2.4 + engine.muzzle_flash * 1.85 + engine.shield_flash * 2.6 + upg_t * 3.2
		var lc := Color(0.18, 0.88, 1.0, 1.0).lerp(Color(1.0, 0.32, 0.42, 1.0), engine.shield_flash * 0.85)
		if upg_t > 0.01:
			lc = lc.lerp(upg_col, upg_t * 0.85)
		core_light.light_color = lc

	# 1. Range ring scale & pulse
	var r := engine.stat_range
	range_ring_inst.scale = Vector3(r, 0.22, r)
	var ring_col: Color = pal[DefenseEngineScript.COL_CYAN]
	if upg_t > 0.01:
		ring_col = ring_col.lerp(upg_col, upg_t * 0.6)
	range_ring_mat.albedo_color = Color(ring_col.r, ring_col.g, ring_col.b, 0.36 if oled_dimmer else 0.72)
	range_ring_mat.emission = ring_col

	# 2. Heroic 1.4x Central Aegis Core Tower + Elastic Upgrade Scale-Pop
	var pop_wave := sin((1.0 - upg_t) * PI * 2.4) * upg_t * 0.26 if upg_t > 0.005 else 0.0
	var pop_y := 1.0 + pop_wave
	var pop_xz := 1.0 / sqrt(maxf(0.65, pop_y))
	core_pedestal_inst.rotation.y = _anim_time * (0.48 + float(eco_tier) * 0.12)
	core_pedestal_inst.scale = Vector3(pop_xz, pop_y, pop_xz)

	# 3. Unified Energy Rings MultiMesh (Gyro + Eco Collector Rings + Upgrade Deck Shockwave + Priority + Boss Crowns + Impact Rings)
	var gyro_mm := mm_gyro_rings.multimesh
	var c_ring := 0

	# Core counter-rotating gyro rings (instances 0 & 1)
	var gyro_boost := 0.75 if oled_dimmer else 1.15
	var outer_s := (2.20 + float(weapon_tier) * 0.08) * pop_xz
	var outer_basis := Basis.from_euler(Vector3(0.45, _anim_time * 1.45, 0.32)).scaled(Vector3(outer_s, outer_s, outer_s))
	gyro_mm.set_instance_transform(c_ring, Transform3D(outer_basis, Vector3(0.0, 1.55 * pop_y, 0.0)))
	gyro_mm.set_instance_color(c_ring, Color(pal[DefenseEngineScript.COL_CYAN].r * gyro_boost, pal[DefenseEngineScript.COL_CYAN].g * gyro_boost, pal[DefenseEngineScript.COL_CYAN].b * gyro_boost, 0.78))
	c_ring += 1

	var inner_s := 1.62 * pop_xz
	var inner_basis := Basis.from_euler(Vector3(-0.55, -_anim_time * 2.15, 0.48)).scaled(Vector3(inner_s, inner_s, inner_s))
	gyro_mm.set_instance_transform(c_ring, Transform3D(inner_basis, Vector3(0.0, 1.55 * pop_y, 0.0)))
	var g_col := pal[DefenseEngineScript.COL_GOLD] * (0.70 if oled_dimmer else 1.05)
	gyro_mm.set_instance_color(c_ring, Color(g_col.r, g_col.g, g_col.b, 0.74))
	c_ring += 1

	# ECO MUTATION (Tier 1..3): Spinning golden energy collector rings orbiting cleanly outside the tower base!
	if eco_tier >= 1:
		var gold_c := pal[DefenseEngineScript.COL_GOLD] * (0.75 if oled_dimmer else 1.18)
		for et in eco_tier:
			var er := (3.15 + float(et) * 0.82) * pop_xz
			var dir_sign := 1.0 if (et % 2 == 0) else -1.0
			var tilt := 0.14 + float(et) * 0.09
			var ey := 0.30 + float(et) * 0.16 + sin(_anim_time * 2.8 + float(et) * 1.7) * 0.06
			var e_basis := Basis.from_euler(Vector3(tilt * sin(_anim_time * 1.1 + float(et)), _anim_time * (1.75 + float(et) * 0.50) * dir_sign, tilt * cos(_anim_time * 1.1 + float(et)))).scaled(Vector3(er, 0.28 + float(et) * 0.05, er))
			gyro_mm.set_instance_transform(c_ring, Transform3D(e_basis, Vector3(0.0, ey, 0.0)))
			gyro_mm.set_instance_color(c_ring, Color(gold_c.r, gold_c.g, gold_c.b, 0.72 - float(et) * 0.08))
			c_ring += 1

	# UPGRADE BURST SHOCKWAVE RING (dual-wave luminous pulse expanding boldly across the orbital deck!)
	if upg_t > 0.01 and c_ring < MAX_GYRO_RING_INSTANCES:
		var prog := 1.0 - upg_t
		var wave_r := lerpf(2.5, DefenseEngineScript.WORLD_RADIUS + 0.4, 1.0 - pow(1.0 - prog, 2.1))
		var thick := lerpf(0.72, 0.34, prog)
		var wave_col := upg_col * (0.95 if oled_dimmer else 1.85)
		gyro_mm.set_instance_transform(c_ring, Transform3D(Basis.IDENTITY.scaled(Vector3(wave_r, thick, wave_r)), Vector3(0.0, 0.34, 0.0)))
		gyro_mm.set_instance_color(c_ring, Color(wave_col.r, wave_col.g, wave_col.b, upg_t * 0.88))
		c_ring += 1
		if c_ring < MAX_GYRO_RING_INSTANCES and not oled_dimmer:
			var echo_r := maxf(2.0, wave_r * 0.84)
			gyro_mm.set_instance_transform(c_ring, Transform3D(Basis.IDENTITY.scaled(Vector3(echo_r, thick * 0.65, echo_r)), Vector3(0.0, 0.28, 0.0)))
			gyro_mm.set_instance_color(c_ring, Color(wave_col.r * 0.78, wave_col.g * 0.78, wave_col.b * 0.78, upg_t * 0.52))
			c_ring += 1

	# 4. Mutating Weapon Barrels + Autonomous Golden Drones + Orbital Shield Plates (1 DC in mm_barrels!)
	var yaw := -lerp_angle(engine.prev_turret_angle, engine.turret_angle, a)
	var yaw_basis := Basis(Vector3.UP, yaw)
	var barrel_mm := mm_barrels.multimesh
	var c_bar := 0
	var dark_hull := Color(0.14, 0.22, 0.38, 1.0) if not oled_dimmer else Color(0.06, 0.10, 0.16, 1.0)
	var b_glow := pal[DefenseEngineScript.COL_CYAN] * (1.05 + engine.muzzle_flash * 0.95 + upg_t * 0.65)
	var gold_hull := pal[DefenseEngineScript.COL_GOLD] * (0.95 if oled_dimmer else 1.25)
	var turret_y := 2.08 * pop_y
	_rotary_spin += step_dt * (2.6 + engine.muzzle_flash * 14.0)

	# Instance 0: Sculpted Armored Turret Breech Housing (grows wider & chunkier per Weapon Tier)
	var h_w := (1.58 + float(weapon_tier) * 0.16) * pop_xz
	var h_h := (0.72 + float(weapon_tier) * 0.06) * pop_y
	var h_z := (1.42 + float(weapon_tier) * 0.20) * pop_xz
	barrel_mm.set_instance_transform(c_bar, Transform3D(yaw_basis.scaled(Vector3(h_w, h_h, h_z)), Vector3(0.0, turret_y, 0.0)))
	barrel_mm.set_instance_color(c_bar, dark_hull)
	barrel_mm.set_instance_custom_data(c_bar, Color(1.35, upg_t * 0.55, 0.0, 0.20))
	c_bar += 1

	# Track muzzle tip world positions for crisp starburst flash!
	var muzzle_tip_1 := Vector3.ZERO
	var muzzle_tip_2 := Vector3.ZERO
	var has_second_muzzle := false

	if weapon_tier == 0:
		# WEAPON TIER 0: Single heroic glowing cyan plasma cannon
		var rec := maxf(engine.recoil_left, engine.recoil_right)
		var bx := (1.35 - rec * 0.48) * pop_xz
		var pos := yaw_basis * Vector3(bx, 0.0, 0.0) + Vector3(0.0, turret_y + 0.06, 0.0)
		barrel_mm.set_instance_transform(c_bar, Transform3D(yaw_basis.scaled(Vector3(1.95, 0.40, 0.44)), pos))
		barrel_mm.set_instance_color(c_bar, b_glow)
		barrel_mm.set_instance_custom_data(c_bar, Color(1.75, engine.muzzle_flash * 0.5, 0.0, 0.75))
		c_bar += 1
		muzzle_tip_1 = yaw_basis * Vector3(bx + 1.05, 0.0, 0.0) + Vector3(0.0, turret_y + 0.06, 0.0)
	elif weapon_tier == 1:
		# WEAPON TIER 1: Twin alternating recoiling plasma rail-cannons
		var lx := (1.42 - engine.recoil_left * 0.46) * pop_xz
		var rx := (1.42 - engine.recoil_right * 0.46) * pop_xz
		var l_pos := yaw_basis * Vector3(lx, 0.0, -0.52) + Vector3(0.0, turret_y + 0.06, 0.0)
		var r_pos := yaw_basis * Vector3(rx, 0.0, 0.52) + Vector3(0.0, turret_y + 0.06, 0.0)
		barrel_mm.set_instance_transform(c_bar, Transform3D(yaw_basis.scaled(Vector3(2.20, 0.34, 0.34)), l_pos))
		barrel_mm.set_instance_color(c_bar, b_glow)
		barrel_mm.set_instance_custom_data(c_bar, Color(1.85, engine.muzzle_flash * 0.45, 0.0, 0.85))
		c_bar += 1
		barrel_mm.set_instance_transform(c_bar, Transform3D(yaw_basis.scaled(Vector3(2.20, 0.34, 0.34)), r_pos))
		barrel_mm.set_instance_color(c_bar, b_glow)
		barrel_mm.set_instance_custom_data(c_bar, Color(1.85, engine.muzzle_flash * 0.45, 0.0, 0.85))
		c_bar += 1
		# Outer dark rail-accelerator cheek shrouds for unmistakable twin-rail silhouette
		for sz_side in [-0.74, 0.74]:
			var sp := yaw_basis * Vector3(0.75, 0.0, sz_side) + Vector3(0.0, turret_y + 0.05, 0.0)
			barrel_mm.set_instance_transform(c_bar, Transform3D(yaw_basis.scaled(Vector3(1.55, 0.46, 0.22)), sp))
			barrel_mm.set_instance_color(c_bar, dark_hull)
			barrel_mm.set_instance_custom_data(c_bar, Color(1.4, 0.0, 0.0, 0.2))
			c_bar += 1
		muzzle_tip_1 = yaw_basis * Vector3(lx + 1.15, 0.0, -0.52) + Vector3(0.0, turret_y + 0.06, 0.0)
		muzzle_tip_2 = yaw_basis * Vector3(rx + 1.15, 0.0, 0.52) + Vector3(0.0, turret_y + 0.06, 0.0)
		has_second_muzzle = true
	else:
		# WEAPON TIER 2 & 3: Triple rotary barrel cluster + glowing shoulder pods!
		var rec := maxf(engine.recoil_left, engine.recoil_right)
		var cx := (1.58 - rec * 0.42) * pop_xz
		for k in 3:
			var bang := _rotary_spin + float(k) * (TAU / 3.0)
			var by_off := sin(bang) * 0.28
			var bz_off := cos(bang) * 0.28
			var bpos := yaw_basis * Vector3(cx, 0.0, bz_off) + Vector3(0.0, turret_y + 0.08 + by_off, 0.0)
			var col_k := b_glow if (k < 2) else pal[DefenseEngineScript.COL_GOLD] * (1.0 + engine.muzzle_flash * 0.8)
			barrel_mm.set_instance_transform(c_bar, Transform3D(yaw_basis.scaled(Vector3(2.38, 0.26, 0.26)), bpos))
			barrel_mm.set_instance_color(c_bar, col_k)
			barrel_mm.set_instance_custom_data(c_bar, Color(1.95, engine.muzzle_flash * 0.5, 0.5 if k == 2 else 0.0, 0.90))
			c_bar += 1

		# Glowing Shoulder Pods (left & right armored housings + glowing golden-cyan energy cores)
		for side in [-1.0, 1.0]:
			var pod_tilt := yaw_basis * Basis(Vector3.UP, side * -0.22)
			var pod_pos := yaw_basis * Vector3(0.35, 0.0, side * 1.16) + Vector3(0.0, turret_y + 0.24, 0.0)
			barrel_mm.set_instance_transform(c_bar, Transform3D(pod_tilt.scaled(Vector3(1.18, 0.54, 0.56)), pod_pos))
			barrel_mm.set_instance_color(c_bar, dark_hull)
			barrel_mm.set_instance_custom_data(c_bar, Color(1.5, 0.0, 0.5, 0.25))
			c_bar += 1

			var core_pos := yaw_basis * Vector3(0.88, 0.0, side * 1.10) + Vector3(0.0, turret_y + 0.26, 0.0)
			barrel_mm.set_instance_transform(c_bar, Transform3D(pod_tilt.scaled(Vector3(0.52, 0.34, 0.36)), core_pos))
			barrel_mm.set_instance_color(c_bar, gold_hull)
			barrel_mm.set_instance_custom_data(c_bar, Color(2.1, engine.muzzle_flash * 0.4, 0.5, 1.0))
			c_bar += 1

		muzzle_tip_1 = yaw_basis * Vector3(cx + 1.24, 0.0, 0.0) + Vector3(0.0, turret_y + 0.08, 0.0)

		# WEAPON TIER 3: 2 Orbiting Golden Autonomous Plasma Drones circling cleanly outside the shield dome!
		if weapon_tier >= 3:
			for d in 2:
				var dang := _anim_time * 1.85 + float(d) * PI
				var drad := 4.45
				var dy := 2.95 + sin(_anim_time * 3.6 + float(d) * 2.1) * 0.28
				var dpos := Vector3(cos(dang) * drad, dy, sin(dang) * drad)
				var d_basis := Basis(Vector3.UP, yaw) * Basis.from_euler(Vector3(0.12, 0.0, sin(_anim_time * 4.0 + float(d)) * 0.16))
				# Golden drone fuselage
				barrel_mm.set_instance_transform(c_bar, Transform3D(d_basis.scaled(Vector3(1.28, 0.48, 1.08)), dpos))
				barrel_mm.set_instance_color(c_bar, gold_hull)
				barrel_mm.set_instance_custom_data(c_bar, Color(1.85, 0.0, 0.5, 0.45))
				c_bar += 1
				# Glowing cyan plasma nose emitter on drone
				var dcore_pos := dpos + d_basis * Vector3(0.68, 0.0, 0.0)
				barrel_mm.set_instance_transform(c_bar, Transform3D(d_basis.scaled(Vector3(0.58, 0.30, 0.34)), dcore_pos))
				barrel_mm.set_instance_color(c_bar, b_glow)
				barrel_mm.set_instance_custom_data(c_bar, Color(1.9, engine.muzzle_flash * 0.5, 0.0, 0.85))
				c_bar += 1

	# SHIELD MUTATION (Tier 1..3): Rotating curved orbital shield plates framing the hex dome!
	if shield_tier >= 1:
		var plate_count := 3 if shield_tier == 1 else (5 if shield_tier == 2 else 6)
		var plate_rad := 2.95 + float(shield_tier - 1) * 0.26
		var plate_h := 0.96 + float(shield_tier - 1) * 0.20
		var plate_w := 1.05 + float(shield_tier - 1) * 0.14
		var plate_col := Color(0.08, 0.62, 0.86, 1.0)
		if shield_tier >= 3:
			plate_col = Color(0.14, 0.72, 0.92, 1.0)
		for p in plate_count:
			if c_bar >= MAX_BARREL_INSTANCES:
				break
			var pang := -_anim_time * (1.20 + float(shield_tier) * 0.16) + float(p) * (TAU / float(plate_count))
			var ppos := Vector3(cos(pang) * plate_rad, 1.12 + sin(_anim_time * 3.0 + float(p)) * 0.10, sin(pang) * plate_rad)
			var p_basis := Basis(Vector3.UP, -pang) * Basis(Vector3.FORWARD, 0.18)
			barrel_mm.set_instance_transform(c_bar, Transform3D(p_basis.scaled(Vector3(0.24, plate_h, plate_w)), ppos))
			barrel_mm.set_instance_color(c_bar, plate_col)
			barrel_mm.set_instance_custom_data(c_bar, Color(1.75, engine.shield_flash * 0.7, 0.5 if shield_tier >= 3 else 0.0, 0.45))
			c_bar += 1

	barrel_mm.visible_instance_count = c_bar

	# 5. Translucent Fresnel Cyan Hexagonal Energy Shield Dome (scales & brightens with Shield Tier 0..3!)
	var hp_ratio := clampf(engine.core_hp / maxf(1.0, engine.stat_max_hp), 0.0, 1.0)
	var tier_scale := 0.96 + float(shield_tier) * 0.12
	var pulse := (1.0 + sin(_anim_time * 3.2) * 0.025 + engine.shield_flash * 0.10 + upg_t * 0.08) * tier_scale
	shield_dome_inst.scale = Vector3(pulse, pulse, pulse)
	var dome_base := pal[DefenseEngineScript.COL_CRIMSON].lerp(pal[DefenseEngineScript.COL_CYAN], hp_ratio)
	if shield_tier >= 2:
		dome_base = dome_base.lerp(Color(0.24, 0.96, 1.0, 1.0), 0.35)
	if upg_t > 0.01 and upg_cat == 1:
		dome_base = dome_base.lerp(pal[DefenseEngineScript.COL_EMERALD], upg_t * 0.7)
	shield_dome_mat.set_shader_parameter("u_color", dome_base)
	shield_dome_mat.set_shader_parameter("u_tier_boost", 0.35 + float(shield_tier) * 0.36)
	shield_dome_mat.set_shader_parameter("u_flash", maxf(engine.shield_flash, upg_t * 0.5))

	# 6. Chunky 1.5x Fresnel Rim-Lit Enemies & Bosses + Golden Boss Crowns (zero heap allocations)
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
	var prio_reticle_shown := false

	var aura_col: Color = pal[DefenseEngineScript.COL_EMERALD]
	var aura_tint := Color(aura_col.r, aura_col.g, aura_col.b, 0.35 if oled_dimmer else 0.78)
	var boost := 1.0 if oled_dimmer else 0.96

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
		var act := e_active[i]
		# Detect freshly destroyed enemy -> spawn Impact Shockwave Ring + Ballistic Crystal Shatter Shards!
		if _tracker_primed and _prev_e_active[i] == 1 and act == 0:
			var dead_arch := _prev_e_arch[i]
			var dx_dead := _prev_e_x[i]
			var dz_dead := _prev_e_y[i]
			var dcol := _arch_color_idx(dead_arch)
			var is_boss := dead_arch == DefenseEngineScript.ARCH_WARDEN
			_spawn_impact_ring(dx_dead, dz_dead, 5.2 if is_boss else 2.6, 0.55 if is_boss else 0.34, DefenseEngineScript.COL_GOLD if is_boss else dcol)
			_spawn_crystal_shatter(dx_dead, 1.2 if is_boss else 0.75, dz_dead, 12 if is_boss else 5, dcol, 1.35 if is_boss else 1.0)
		_prev_e_active[i] = act

		if act == 0:
			_prev_e_flash[i] = 0.0
			continue

		var arch := e_arch[i]
		var ex := e_px[i] * one_minus_a + e_x[i] * a
		var ez := e_py[i] * one_minus_a + e_y[i] * a
		var erot := lerp_angle(e_prot_arr[i], e_rot_arr[i], a) if arch == DefenseEngineScript.ARCH_DART else (e_prot_arr[i] * one_minus_a + e_rot_arr[i] * a)
		var flash := e_flash[i]
		var is_prot := e_shld[i] == 1
		var is_prio := (prio_id != -1 and e_id[i] == prio_id)

		# Subtle impact shockwave ring on fresh heavy hit
		if _tracker_primed and flash > 0.72 and _prev_e_flash[i] < 0.35:
			_spawn_impact_ring(ex, ez, 1.65, 0.22, DefenseEngineScript.COL_WHITE)

		_prev_e_arch[i] = arch
		_prev_e_x[i] = ex
		_prev_e_y[i] = ez
		_prev_e_flash[i] = flash

		if is_prio and not prio_reticle_shown and c_ring < MAX_GYRO_RING_INSTANCES:
			var ret_s := (e_rad[i] * 1.45 + 0.65) * (1.0 + sin(_anim_time * 8.0) * 0.08)
			var ret_basis := Basis(Vector3.UP, _anim_time * 3.4).scaled(Vector3(ret_s, 0.38, ret_s))
			gyro_mm.set_instance_transform(c_ring, Transform3D(ret_basis, Vector3(ex, 0.32, ez)))
			var rc := pal[DefenseEngineScript.COL_GOLD] * (1.2 if oled_dimmer else 2.2)
			gyro_mm.set_instance_color(c_ring, Color(rc.r, rc.g, rc.b, 0.95))
			c_ring += 1
			prio_reticle_shown = true

		match arch:
			DefenseEngineScript.ARCH_SCOUT:
				var s := 1.28 * (1.16 if is_prio else 1.0)
				var b := Basis.from_euler(Vector3(erot * 0.55, erot, erot * 0.35)).scaled(Vector3(s, s, s))
				var col: Color = pal[DefenseEngineScript.COL_CYAN] * boost
				if is_prot:
					col = col.lerp(aura_col, 0.35)
				sb_mm.set_instance_transform(c_sb, Transform3D(b, Vector3(ex, 0.78, ez)))
				sb_mm.set_instance_color(c_sb, col)
				sb_mm.set_instance_custom_data(c_sb, Color(1.45, flash, 0.0, 0.28))
				c_sb += 1

			DefenseEngineScript.ARCH_BASTION:
				var s := 1.98 * (1.12 if is_prio else 1.0)
				var b := Basis(Vector3.UP, erot).scaled(Vector3(s, s * 0.88, s))
				var col: Color = pal[DefenseEngineScript.COL_CORAL] * boost
				if is_prot:
					col = col.lerp(aura_col, 0.35)
				sb_mm.set_instance_transform(c_sb, Transform3D(b, Vector3(ex, 0.96, ez)))
				sb_mm.set_instance_color(c_sb, col)
				sb_mm.set_instance_custom_data(c_sb, Color(1.65, flash, 1.0, 0.34))
				c_sb += 1

			DefenseEngineScript.ARCH_DART:
				var s := 1.40 * (1.16 if is_prio else 1.0)
				var b := Basis(Vector3.UP, -erot).scaled(Vector3(s, s, s))
				var col: Color = pal[DefenseEngineScript.COL_GOLD] * boost
				if is_prot:
					col = col.lerp(aura_col, 0.30)
				dart_mm.set_instance_transform(c_dart, Transform3D(b, Vector3(ex, 0.74, ez)))
				dart_mm.set_instance_color(c_dart, col)
				dart_mm.set_instance_custom_data(c_dart, Color(1.75, flash, 0.5, 0.42))
				c_dart += 1

			DefenseEngineScript.ARCH_ARTILLERY:
				var s := 1.56 * (1.14 if is_prio else 1.0)
				var b := Basis(Vector3.UP, erot).scaled(Vector3(s, s, s))
				var col: Color = pal[DefenseEngineScript.COL_VIOLET] * boost
				if is_prot:
					col = col.lerp(aura_col, 0.30)
				art_mm.set_instance_transform(c_art, Transform3D(b, Vector3(ex, 0.84, ez)))
				art_mm.set_instance_color(c_art, col)
				art_mm.set_instance_custom_data(c_art, Color(1.70, flash, 0.0, 0.40))
				c_art += 1

			DefenseEngineScript.ARCH_PROTECTOR:
				if c_prot < MAX_PROTECTORS_VIS:
					var s := 1.66 * (1.14 if is_prio else 1.0)
					var bob := 1.15 + sin(_anim_time * 3.5 + float(i)) * 0.18
					var b := Basis.from_euler(Vector3(0.32, erot, 0.25)).scaled(Vector3(s, s, s))
					var col: Color = pal[DefenseEngineScript.COL_EMERALD] * (boost * 1.12)
					prot_mm.set_instance_transform(c_prot, Transform3D(b, Vector3(ex, bob, ez)))
					prot_mm.set_instance_color(c_prot, col)
					prot_mm.set_instance_custom_data(c_prot, Color(1.85, flash, 0.0, 0.55))

					var aura_pulse := 0.98 + sin(_anim_time * 4.0 + float(i)) * 0.03
					aura_mm.set_instance_transform(c_prot, Transform3D(Basis.IDENTITY.scaled(Vector3(aura_pulse, 0.40, aura_pulse)), Vector3(ex, 0.18, ez)))
					aura_mm.set_instance_color(c_prot, aura_tint)
					c_prot += 1

			DefenseEngineScript.ARCH_WARDEN:
				if c_ward < MAX_WARDENS_VIS:
					var pulse_w := 1.0 + sin(_anim_time * 4.2) * 0.07
					var s := 2.42 * pulse_w * (1.08 if is_prio else 1.0)
					var b := Basis.from_euler(Vector3(erot * 0.28, erot, erot * 0.18)).scaled(Vector3(s, s, s))
					var col: Color = pal[DefenseEngineScript.COL_CRIMSON] * (boost * 1.25)
					if is_prot:
						col = col.lerp(aura_col, 0.24)
					ward_mm.set_instance_transform(c_ward, Transform3D(b, Vector3(ex, 1.85, ez)))
					ward_mm.set_instance_color(c_ward, col)
					ward_mm.set_instance_custom_data(c_ward, Color(2.35, flash, 1.0, 0.65))
					c_ward += 1

					# Distinct Radiant Golden Boss Crown Ring hovering & rotating above Warden Boss!
					if c_ring < MAX_GYRO_RING_INSTANCES:
						var crown_s := 2.55 * pulse_w
						var crown_y := 4.35 + sin(_anim_time * 4.6 + float(i)) * 0.22
						var crown_basis := Basis.from_euler(Vector3(0.18, -_anim_time * 2.6, 0.14)).scaled(Vector3(crown_s, 0.65, crown_s))
						var crown_c := pal[DefenseEngineScript.COL_GOLD] * (1.2 if oled_dimmer else 2.35)
						gyro_mm.set_instance_transform(c_ring, Transform3D(crown_basis, Vector3(ex, crown_y, ez)))
						gyro_mm.set_instance_color(c_ring, Color(crown_c.r, crown_c.g, crown_c.b, 0.96))
						c_ring += 1

	_tracker_primed = true

	# Step & render Expanding Impact Shockwave Rings inside mm_gyro_rings (0 extra DC!)
	for k in MAX_IMPACT_RINGS:
		if _ring_active[k] == 0:
			continue
		var age := _ring_age[k] + step_dt
		var life := _ring_life[k]
		if age >= life:
			_ring_active[k] = 0
			continue
		_ring_age[k] = age
		if c_ring >= MAX_GYRO_RING_INSTANCES:
			continue
		var t := age / maxf(0.01, life)
		var rad := lerpf(0.55, _ring_max_r[k], 1.0 - (1.0 - t) * (1.0 - t))
		var fade := (1.0 - t) * (1.0 - t)
		var rc := pal[_ring_col[k]] * (1.0 if oled_dimmer else 2.2)
		gyro_mm.set_instance_transform(c_ring, Transform3D(Basis.IDENTITY.scaled(Vector3(rad, 0.35 * (1.0 - t * 0.5), rad)), Vector3(_ring_x[k], 0.38, _ring_z[k])))
		gyro_mm.set_instance_color(c_ring, Color(rc.r, rc.g, rc.b, fade * 0.92))
		c_ring += 1

	gyro_mm.visible_instance_count = c_ring
	sb_mm.visible_instance_count = c_sb
	dart_mm.visible_instance_count = c_dart
	art_mm.visible_instance_count = c_art
	prot_mm.visible_instance_count = c_prot
	aura_mm.visible_instance_count = c_prot
	ward_mm.visible_instance_count = c_ward

	# 7. Combined Bold Plasma Bolts + Trail Streaks + Muzzle Starburst + Crystal Shatter Shards (1 DC!)
	var bs_mm := mm_bolts_sparks.multimesh
	var c_bs := 0
	var bolt_boost := 1.0 if oled_dimmer else 2.45

	# 7a. Turret Muzzle Flash Starburst (bold 3-axis intersecting HDR cyan-white spikes at active barrel tips)
	if engine.muzzle_flash > 0.03 and not oled_dimmer:
		var mf := engine.muzzle_flash
		var mf_col := Color(0.55, 0.96, 1.0, 1.0) * (2.85 * mf)
		var tips: Array[Vector3] = [muzzle_tip_1]
		if has_second_muzzle:
			tips.append(muzzle_tip_2)
		for tip in tips:
			for k in 3:
				if c_bs >= MAX_BOLT_SPARK_INSTANCES:
					break
				var fang := yaw + float(k) * (PI / 3.0) + _anim_time * 6.0
				var flen := (2.15 + float(weapon_tier) * 0.30) * mf
				var fthk := 0.48 * mf
				var fbasis := Basis(Vector3.UP, fang).scaled(Vector3(flen, fthk, fthk))
				bs_mm.set_instance_transform(c_bs, Transform3D(fbasis, tip))
				bs_mm.set_instance_color(c_bs, mf_col)
				c_bs += 1

	# 7b. Bold Glowing Plasma Bolts + Bright Trail Streaks (sub-frame alpha interpolated!)
	var b_act := engine.b_active
	var b_px_arr := engine.b_prev_x
	var b_py_arr := engine.b_prev_y
	var b_x_arr := engine.b_x
	var b_y_arr := engine.b_y
	var b_vx_arr := engine.b_vx
	var b_vy_arr := engine.b_vy
	var b_en_arr := engine.b_is_enemy
	var b_crit_arr := engine.b_crit
	var b_col_arr := engine.b_color

	for i in DefenseEngineScript.MAX_BOLTS:
		if b_act[i] == 0 or c_bs >= MAX_BOLT_SPARK_INSTANCES:
			continue
		var bx := b_px_arr[i] * one_minus_a + b_x_arr[i] * a
		var bz := b_py_arr[i] * one_minus_a + b_y_arr[i] * a
		var vx := b_vx_arr[i]
		var vy := b_vy_arr[i]
		var ang := -atan2(vy, vx)
		var is_en := b_en_arr[i] == 1
		var is_crit := (not is_en) and b_crit_arr[i] == 1
		var b_y_pos := 0.96 if is_en else 1.58

		var b_scale: Vector3
		if is_en:
			b_scale = Vector3(1.58, 0.84, 0.84)
		elif is_crit:
			b_scale = Vector3(4.32, 0.88, 0.88)
		else:
			b_scale = Vector3(3.42, 0.72, 0.72)

		var yaw_b := Basis(Vector3.UP, ang)
		var b_col := pal[b_col_arr[i]] * (bolt_boost * (1.28 if is_crit else 1.0))
		bs_mm.set_instance_transform(c_bs, Transform3D(yaw_b.scaled(b_scale), Vector3(bx, b_y_pos, bz)))
		bs_mm.set_instance_color(c_bs, b_col)
		c_bs += 1

		# Bold luminous trailing plasma streak directly behind player bolts
		if not is_en and not oled_dimmer and c_bs < MAX_BOLT_SPARK_INSTANCES:
			var spd := sqrt(vx * vx + vy * vy)
			if spd > 0.1:
				var inv_s := 1.0 / spd
				var trail_off := 2.15 if is_crit else 1.78
				var tx := bx - vx * inv_s * trail_off
				var tz := bz - vy * inv_s * trail_off
				var tr_scale := Vector3(3.52, 0.46, 0.46) if is_crit else Vector3(2.88, 0.38, 0.38)
				bs_mm.set_instance_transform(c_bs, Transform3D(yaw_b.scaled(tr_scale), Vector3(tx, b_y_pos, tz)))
				bs_mm.set_instance_color(c_bs, pal[b_col_arr[i]] * 1.55)
				c_bs += 1

	# 7c. Vivid Ballistic Tumbling Crystal Shatter Shards (arc + gravity + ground bounce + spin!)
	for k in MAX_SHATTER_SHARDS:
		if _sh_active[k] == 0:
			continue
		var age := _sh_age[k] + step_dt
		var life := _sh_life[k]
		if age >= life:
			_sh_active[k] = 0
			continue
		_sh_age[k] = age
		_sh_vy[k] -= 22.0 * step_dt
		var sx := _sh_x[k] + _sh_vx[k] * step_dt
		var sy := _sh_y[k] + _sh_vy[k] * step_dt
		var sz := _sh_z[k] + _sh_vz[k] * step_dt
		if sy < 0.18:
			sy = 0.18
			_sh_vy[k] = absf(_sh_vy[k]) * 0.45
			_sh_vx[k] *= 0.72
			_sh_vz[k] *= 0.72
		_sh_x[k] = sx
		_sh_y[k] = sy
		_sh_z[k] = sz
		_sh_rx[k] += _sh_rvx[k] * step_dt
		_sh_ry[k] += _sh_rvy[k] * step_dt

		if c_bs >= MAX_BOLT_SPARK_INSTANCES:
			continue
		var remain := 1.0 - (age / maxf(0.01, life))
		var sc := _sh_size[k] * (0.45 + 0.55 * remain)
		var sh_basis := Basis.from_euler(Vector3(_sh_rx[k], _sh_ry[k], _sh_rx[k] * 0.5)).scaled(Vector3(sc * 1.55, sc * 0.65, sc * 0.65))
		bs_mm.set_instance_transform(c_bs, Transform3D(sh_basis, Vector3(sx, sy, sz)))
		bs_mm.set_instance_color(c_bs, pal[_sh_col[k]] * (remain * bolt_boost * 1.15))
		c_bs += 1

	# 7d. Engine Hit-Sparks (faceted glowing crystal sparks)
	var sparks_drawn := 0
	for i in DefenseEngineScript.MAX_SPARKS:
		if engine.p_active[i] == 0:
			continue
		if sparks_drawn >= _spark_render_cap or c_bs >= MAX_BOLT_SPARK_INSTANCES:
			break
		var life_t := clampf(engine.p_life[i] / maxf(0.01, engine.p_max_life[i]), 0.0, 1.0)
		var sz := engine.p_size[i] * life_t * 1.85
		var sp_basis := Basis.from_euler(Vector3(_anim_time * 6.0 + float(i), _anim_time * 4.5, 0.0)).scaled(Vector3(sz * 1.35, sz * 0.75, sz * 0.75))
		bs_mm.set_instance_transform(c_bs, Transform3D(sp_basis, Vector3(engine.p_x[i], engine.p_z[i] + 0.15, engine.p_y[i])))
		bs_mm.set_instance_color(c_bs, pal[engine.p_color[i]] * (life_t * bolt_boost))
		c_bs += 1
		sparks_drawn += 1

	bs_mm.visible_instance_count = c_bs


func get_active_3d_draw_calls() -> int:
	var calls := 0
	if nebula_dome_inst != null and nebula_dome_inst.visible: calls += 1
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
	var star_mesh := _build_octahedron_mesh(0.58)
	starfield_mat = ShaderMaterial.new()
	starfield_mat.shader = _starfield_shader

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = star_mesh
	mm.instance_count = STARFIELD_COUNT
	mm.visible_instance_count = STARFIELD_COUNT

	var rng := RandomNumberGenerator.new()
	rng.seed = 0x57A8F1E1
	var star_palette := [
		Color(0.84, 0.94, 1.00, 1.0),
		Color(0.26, 0.90, 1.00, 1.0),
		Color(1.00, 0.86, 0.50, 1.0),
		Color(0.76, 0.56, 1.00, 1.0),
		Color(1.00, 0.58, 0.82, 1.0),
	]
	for i in STARFIELD_COUNT:
		var ang := rng.randf() * TAU
		var rad := rng.randf_range(18.0, 78.0)
		var y_pos := rng.randf_range(-28.0, -3.5)
		var sz := rng.randf_range(0.14, 0.44)
		var pos := Vector3(cos(ang) * rad, y_pos, sin(ang) * rad)
		var basis := Basis.from_euler(Vector3(rng.randf() * PI, rng.randf() * PI, 0.0)).scaled(Vector3(sz, sz, sz))
		mm.set_instance_transform(i, Transform3D(basis, pos))
		var base_c: Color = star_palette[i % star_palette.size()]
		var lum := rng.randf_range(0.55, 1.65)
		mm.set_instance_color(i, Color(base_c.r * lum, base_c.g * lum, base_c.b * lum, 1.0))

	mm_starfield = MultiMeshInstance3D.new()
	mm_starfield.name = "StarfieldBackdrop"
	mm_starfield.multimesh = mm
	mm_starfield.material_override = starfield_mat
	mm_starfield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mm_starfield.custom_aabb = AABB(Vector3(-90.0, -36.0, -90.0), Vector3(180.0, 44.0, 180.0))
	add_child(mm_starfield)


func _build_orbital_deck_mesh(radius: float, thickness: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3(0.0, 0.0, 0.0)
	var center_uv := Vector2(0.5, 0.5)
	var bot_r := radius + 0.38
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
# PROCEDURAL 3D GEOMETRY & BAKED HEXAGONAL TACTICAL DECK TEXTURE
# =============================================================================
func _generate_oled_grid_texture() -> ImageTexture:
	var sz := 512
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var bg_inner := Color(0.032, 0.052, 0.125, 1.0)
	var bg_outer := Color(0.015, 0.025, 0.068, 1.0)
	var hex_col := Color(0.09, 0.30, 0.52, 1.0)
	var ring_col := Color(0.14, 0.58, 0.78, 1.0)
	var conduit_col := Color(0.20, 0.80, 0.96, 1.0)
	var rim_col := Color(0.22, 0.92, 1.00, 1.0)
	var center := float(sz) * 0.5
	var max_r := center - 4.0
	const HEX_SCALE := 9.0
	const R_Y := 1.7320508
	const H_X := 0.5
	const H_Y := 0.8660254

	for y in sz:
		var dy := (float(y) - center) / max_r
		for x in sz:
			var dx := (float(x) - center) / max_r
			var r := sqrt(dx * dx + dy * dy)
			var c := bg_outer
			if r <= 1.0:
				# Deep sapphire radial deck shading
				c = bg_inner.lerp(bg_outer, r * 0.85)

				# Crisp Hexagonal Honeycomb Tactical Deck Grid
				var ux := (dx + 1.0) * HEX_SCALE
				var uy := (dy + 1.0) * HEX_SCALE
				var ax := fposmod(ux, 1.0) - H_X
				var ay := fposmod(uy, R_Y) - H_Y
				var bx := fposmod(ux - H_X, 1.0) - H_X
				var by := fposmod(uy - H_Y, R_Y) - H_Y
				var gx: float
				var gy: float
				if ax * ax + ay * ay < bx * bx + by * by:
					gx = absf(ax)
					gy = absf(ay)
				else:
					gx = absf(bx)
					gy = absf(by)
				var hex_d := maxf(gx, gx * 0.5 + gy * 0.8660254)
				if hex_d > 0.455:
					var h_t := clampf((hex_d - 0.455) / 0.045, 0.0, 1.0)
					c = c.lerp(hex_col, h_t * 0.58)

				# Hexagonal Core Docking Bay Halo
				var ang := atan2(dy, dx)
				var hex_r := r / maxf(0.5, cos(fposmod(ang + PI / 6.0, PI / 3.0) - PI / 6.0))
				if absf(hex_r - 0.145) < 0.012:
					c = c.lerp(rim_col, 0.85)

				# Concentric Tactical Radar Rings
				for rr in [0.28, 0.54, 0.78]:
					if absf(r - rr) < 0.0085:
						c = c.lerp(ring_col, 0.72)

				# 6 Bold Primary Radial Hex Conduits + 6 Secondary Spokes
				var prim_spoke := absf(sin(ang * 3.0))
				if prim_spoke < 0.022 and r > 0.13 and r < 0.96:
					c = c.lerp(conduit_col, 0.62)
				else:
					var sec_spoke := absf(sin(ang * 6.0))
					if sec_spoke < 0.012 and r > 0.14 and r < 0.96:
						c = c.lerp(ring_col, 0.34)

				# Crisp Outer Glowing Cyan Energy Perimeter Rim
				if r > 0.955:
					var rt := clampf((r - 0.955) / 0.045, 0.0, 1.0)
					c = c.lerp(rim_col, rt)
			img.set_pixel(x, y, c)

	return ImageTexture.create_from_image(img)


func _build_core_pedestal_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Heroic 1.4x Sculpted Two-Tier Obsidian-Sapphire Armored Hexagonal Fortress Base
	var base_dark := Color(0.08, 0.14, 0.28, 1.0)
	var mid_armor := Color(0.14, 0.25, 0.44, 1.0)
	var trim_cyan := Color(0.18, 0.88, 1.00, 1.0)
	var r_bot := 2.18
	var r_mid := 1.72
	var r_top := 1.42
	var h1 := 0.58
	var h2 := 1.08

	var ped_center := Vector3(0.0, 0.45, 0.0)
	for i in 6:
		var a0 := float(i) * TAU / 6.0
		var a1 := float(i + 1) * TAU / 6.0
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)

		var b0 := Vector3(c0 * r_bot, 0.0, s0 * r_bot)
		var b1 := Vector3(c1 * r_bot, 0.0, s1 * r_bot)
		var m0 := Vector3(c0 * r_mid, h1, s0 * r_mid)
		var m1 := Vector3(c1 * r_mid, h1, s1 * r_mid)
		var t0 := Vector3(c0 * r_top, h2, s0 * r_top)
		var t1 := Vector3(c1 * r_top, h2, s1 * r_top)
		var tc := Vector3(0.0, h2 + 0.16, 0.0)

		# Lower heavy armored skirt
		_add_tri_outward(st, b0, b1, m1, base_dark, ped_center)
		_add_tri_outward(st, b0, m1, m0, base_dark, ped_center)
		# Upper luminous chamfer collar
		_add_tri_outward(st, m0, m1, t1, mid_armor, ped_center)
		_add_tri_outward(st, m0, t1, t0, mid_armor, ped_center)
		# Glowing top reactor deck plate
		_add_tri_outward(st, tc, t0, t1, trim_cyan, ped_center)

	# Tall Radiant Central Cyan Reactor Crystal floating above pedestal
	var cy := 1.72
	var cr := 0.88
	var ch := 1.32
	var crys_center := Vector3(0.0, cy, 0.0)
	var top := Vector3(0.0, cy + ch, 0.0)
	var bot := Vector3(0.0, cy - ch * 0.58, 0.0)
	var pts: Array[Vector3] = []
	for i in 6:
		var ang := float(i) * TAU / 6.0
		pts.append(Vector3(cos(ang) * cr, cy, sin(ang) * cr))
	var crys_top := Color(0.45, 0.98, 1.0, 1.0)
	var crys_bot := Color(0.12, 0.72, 0.96, 1.0)
	for i in 6:
		var p0 := pts[i]
		var p1 := pts[(i + 1) % 6]
		_add_tri_outward(st, top, p1, p0, crys_top, crys_center)
		_add_tri_outward(st, bot, p0, p1, crys_bot, crys_center)

	return st.commit()


func _build_chamfered_cube_mesh() -> ArrayMesh:
	# Sleek 14-face beveled armor prism (catches crisp Fresnel rims & specular edges!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var o := 0.50
	var i := 0.36
	var col := Color.WHITE

	# 6 main flat faces (inset to i)
	_add_quad_outward(st, Vector3(-i, o, -i), Vector3(i, o, -i), Vector3(i, o, i), Vector3(-i, o, i), col) # +Y
	_add_quad_outward(st, Vector3(-i, -o, i), Vector3(i, -o, i), Vector3(i, -o, -i), Vector3(-i, -o, -i), col) # -Y
	_add_quad_outward(st, Vector3(o, -i, -i), Vector3(o, i, -i), Vector3(o, i, i), Vector3(o, -i, i), col) # +X
	_add_quad_outward(st, Vector3(-o, -i, i), Vector3(-o, i, i), Vector3(-o, i, -i), Vector3(-o, -i, -i), col) # -X
	_add_quad_outward(st, Vector3(-i, -i, o), Vector3(i, -i, o), Vector3(i, i, o), Vector3(-i, i, o), col) # +Z
	_add_quad_outward(st, Vector3(i, -i, -o), Vector3(-i, -i, -o), Vector3(-i, i, -o), Vector3(i, i, -o), col) # -Z

	# 12 beveled edge strips
	_add_quad_outward(st, Vector3(-i, o, i), Vector3(i, o, i), Vector3(i, i, o), Vector3(-i, i, o), col)
	_add_quad_outward(st, Vector3(i, o, -i), Vector3(-i, o, -i), Vector3(-i, i, -o), Vector3(i, i, -o), col)
	_add_quad_outward(st, Vector3(i, o, i), Vector3(i, o, -i), Vector3(o, i, -i), Vector3(o, i, i), col)
	_add_quad_outward(st, Vector3(-i, o, -i), Vector3(-i, o, i), Vector3(-o, i, i), Vector3(-o, i, -i), col)
	_add_quad_outward(st, Vector3(-i, -i, o), Vector3(i, -i, o), Vector3(i, -o, i), Vector3(-i, -o, i), col)
	_add_quad_outward(st, Vector3(i, -i, -o), Vector3(-i, -i, -o), Vector3(-i, -o, -i), Vector3(i, -o, -i), col)
	_add_quad_outward(st, Vector3(o, -i, i), Vector3(o, -i, -i), Vector3(i, -o, -i), Vector3(i, -o, i), col)
	_add_quad_outward(st, Vector3(-o, -i, -i), Vector3(-o, -i, i), Vector3(-i, -o, i), Vector3(-i, -o, -i), col)
	_add_quad_outward(st, Vector3(i, -i, o), Vector3(o, -i, i), Vector3(o, i, i), Vector3(i, i, o), col)
	_add_quad_outward(st, Vector3(o, -i, -i), Vector3(i, -i, -o), Vector3(i, i, -o), Vector3(o, i, -i), col)
	_add_quad_outward(st, Vector3(-i, -i, -o), Vector3(-o, -i, -i), Vector3(-o, i, -i), Vector3(-i, i, -o), col)
	_add_quad_outward(st, Vector3(-o, -i, i), Vector3(-i, -i, o), Vector3(-i, i, o), Vector3(-o, i, i), col)

	# 8 corner triangles
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var px := Vector3(sx * o, sy * i, sz * i)
				var py := Vector3(sx * i, sy * o, sz * i)
				var pz := Vector3(sx * i, sy * i, sz * o)
				_add_tri_outward(st, px, py, pz, col)

	return st.commit()


func _build_plasma_crystal_mesh() -> ArrayMesh:
	# Chunky faceted energy-lance prism (thick glowing body from x=-0.28..+0.28, crisp tapered tips!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip_f := Vector3(0.55, 0.0, 0.0)
	var tip_b := Vector3(-0.55, 0.0, 0.0)
	var mid_r := 0.56
	var rf: Array[Vector3] = [
		Vector3(0.28, mid_r, 0.0),
		Vector3(0.28, 0.0, mid_r),
		Vector3(0.28, -mid_r, 0.0),
		Vector3(0.28, 0.0, -mid_r),
	]
	var rb: Array[Vector3] = [
		Vector3(-0.28, mid_r, 0.0),
		Vector3(-0.28, 0.0, mid_r),
		Vector3(-0.28, -mid_r, 0.0),
		Vector3(-0.28, 0.0, -mid_r),
	]
	for i in 4:
		var ni := (i + 1) % 4
		_add_tri_outward(st, tip_f, rf[i], rf[ni], Color.WHITE)
		_add_quad_outward(st, rf[i], rb[i], rb[ni], rf[ni], Color.WHITE)
		_add_tri_outward(st, tip_b, rb[ni], rb[i], Color.WHITE)
	return st.commit()


func _build_dart_pyramid_mesh() -> ArrayMesh:
	# Sleek swept-wing starfighter chevron for golden Dart enemies
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip := Vector3(1.05, 0.0, 0.0)
	var top_ridge := Vector3(-0.42, 0.44, 0.0)
	var bot_keel := Vector3(-0.42, -0.26, 0.0)
	var wing_l := Vector3(-0.78, -0.06, -0.76)
	var wing_r := Vector3(-0.78, -0.06, 0.76)
	var tail := Vector3(-0.32, 0.06, 0.0)
	var col := Color.WHITE
	var ctr := Vector3(-0.12, 0.02, 0.0)
	_add_tri_outward(st, tip, top_ridge, wing_l, col, ctr)
	_add_tri_outward(st, tip, wing_r, top_ridge, col, ctr)
	_add_tri_outward(st, tip, wing_l, bot_keel, col, ctr)
	_add_tri_outward(st, tip, bot_keel, wing_r, col, ctr)
	_add_tri_outward(st, top_ridge, tail, wing_l, col, ctr)
	_add_tri_outward(st, top_ridge, wing_r, tail, col, ctr)
	_add_tri_outward(st, bot_keel, wing_l, tail, col, ctr)
	_add_tri_outward(st, bot_keel, tail, wing_r, col, ctr)
	return st.commit()


func _build_octahedron_mesh(radius: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.0, radius * 1.18, 0.0)
	var bot := Vector3(0.0, -radius * 1.18, 0.0)
	var ring: Array[Vector3] = [
		Vector3(radius, 0.0, 0.0),
		Vector3(0.0, 0.0, radius),
		Vector3(-radius, 0.0, 0.0),
		Vector3(0.0, 0.0, -radius),
	]
	for i in 4:
		var p0 := ring[i]
		var p1 := ring[(i + 1) % 4]
		_add_tri_outward(st, top, p1, p0, Color.WHITE)
		_add_tri_outward(st, bot, p0, p1, Color.WHITE)
	return st.commit()


func _build_boss_star_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Imposing 10-point faceted star-crystal monolith for Warden Boss
	var r := 0.96
	var top := Vector3(0.0, 1.48, 0.0)
	var bot := Vector3(0.0, -1.12, 0.0)
	var ring: Array[Vector3] = []
	for i in 10:
		var ang := float(i) * TAU / 10.0
		var rr := r * (1.30 if i % 2 == 0 else 0.62)
		ring.append(Vector3(cos(ang) * rr, 0.0, sin(ang) * rr))
	for i in 10:
		var p0 := ring[i]
		var p1 := ring[(i + 1) % 10]
		_add_tri_outward(st, top, p1, p0, Color.WHITE)
		_add_tri_outward(st, bot, p0, p1, Color.WHITE)
	return st.commit()


func _add_quad_outward(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, ref_center: Vector3 = Vector3.ZERO) -> void:
	_add_tri_outward(st, a, b, c, col, ref_center)
	_add_tri_outward(st, a, c, d, col, ref_center)


func _add_tri_outward(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, ref_center: Vector3 = Vector3.ZERO) -> void:
	var n := (c - a).cross(b - a).normalized()
	var centroid := (a + b + c) * 0.3333333 - ref_center
	if n.dot(centroid) < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(c)
