class_name Quality
extends RefCounted
## Graphics preset of the detailed battle. "low" is for integrated GPUs (docs/BATALHA_GODOT.md: >= 30 fps on an
## integrated GPU at low): shorter view, cheaper shadows and post-processing, thinner woods, no grass, fewer men on
## the field. Chosen with --quality low|high (the desktop bridge passes it), otherwise from the video adapter type.

static var low := false
static var reason := ""

const LOW_VIEW := 3000.0          # camera far plane (m); fog hides the cut
const LOW_FOG := 0.0011           # minimum fog density so the field fades out before LOW_VIEW
const LOW_TREES := 0.35           # share of trees planted
const LOW_SCALE := 0.6            # 3D render scale (FSR 1 upscales to the window)
const LOW_SHADOW := 250.0         # sun shadow distance (m)
const LOW_BUDGET := 220           # weighted load per side on the field (the rest waits as reserve)


static func detect(args: Dictionary) -> void:
	var q := String(args.get("quality", "auto"))
	if q == "low" or q == "high":
		low = q == "low"
		reason = "--quality " + q
	else:
		# Direct3D 12 reports Intel UHD as a discrete adapter, so the name is checked too
		var adapter := RenderingServer.get_video_adapter_name()
		var by_name := RegEx.create_from_string("(?i)Intel.*(UHD|HD Graphics|Iris)|Radeon\\(TM\\) Graphics|Radeon Graphics|Radeon Vega").search(adapter) != null
		low = by_name or RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU
		reason = "GPU %s (%s)" % ["integrada" if low else "dedicada", adapter]
	print("QUALITY ", "low" if low else "high", " - ", reason, " - driver ", RenderingServer.get_current_rendering_driver_name())


## Viewport and global renderer settings; call before the 3D world is built.
static func apply_viewport(vp: Viewport) -> void:
	if not low:
		return
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.use_taa = false
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	vp.scaling_3d_scale = LOW_SCALE
	RenderingServer.directional_shadow_atlas_set_size(2048, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)


## Sun and environment built by EnvironmentBuilder.
static func apply_environment(sun: DirectionalLight3D, env: Environment) -> void:
	if not low:
		return
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = LOW_SHADOW
	sun.directional_shadow_split_1 = 0.2
	sun.directional_shadow_blend_splits = false
	env.ssr_enabled = false
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.sdfgi_enabled = false
	env.volumetric_fog_enabled = false
	env.glow_enabled = false
	if env.sky:
		env.sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.fog_density = maxf(env.fog_density, LOW_FOG)


static func apply_camera(cam: Camera3D) -> void:
	if low:
		cam.far = LOW_VIEW


static func budget(value: int) -> int:
	return mini(value, LOW_BUDGET) if low else value
