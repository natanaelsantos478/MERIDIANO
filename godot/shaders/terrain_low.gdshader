shader_type spatial;
// Terreno leve do Meridiano (modo leve, placas integradas). Gerado a partir do shader do Terrain3D 1.1:
// declaracoes, funcoes e vertex() originais (relevo identico); fragment() mais simples. O fragment() completo do
// Terrain3D derruba o driver Vulkan da Intel UHD (testado no i5-1035G1).
// Cor: os 4 pontos vizinhos da grade de controle misturados com peso suave (sem degraus), cada um com sua textura
// de base e de cobertura, vezes a foto de satelite.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, skip_vertex_transform;





































group_uniforms private;
uniform vec3 _target_pos = vec3(0.f);
uniform float _mesh_size = 48.f;
uniform float _subdiv = 1.f;
uniform float _tessellation_level = 0.f;
uniform uint _background_mode = 1u; 
uniform uint _mouse_layer = 0x80000000u; 
uniform float _vertex_spacing = 1.0;
uniform float _vertex_density = 1.0; 
uniform float _region_size = 1024.0;
uniform float _region_texel_size = 0.0009765625; 
uniform int _region_map_size = 32;
uniform int _region_map[1024];
uniform vec2 _region_locations[1024];


uniform float _texture_normal_depth_array[32];
uniform float _texture_ao_strength_array[32];
uniform float _texture_ao_affect_array[32];
uniform float _texture_roughness_mod_array[32];
uniform float _texture_uv_scale_array[32];
uniform vec2 _texture_detile_array[32];
uniform vec4 _texture_color_array[32];
uniform highp sampler2DArray _height_maps : repeat_disable;
uniform highp sampler2DArray _control_maps : repeat_disable;



uniform highp sampler2DArray _color_maps : source_color,  filter_linear_mipmap_anisotropic , repeat_disable;
uniform highp sampler2DArray _texture_array_albedo : source_color,  filter_linear_mipmap_anisotropic , repeat_enable;
uniform highp sampler2DArray _texture_array_normal : hint_normal,  filter_linear_mipmap_anisotropic , repeat_enable;
uniform vec3 _light_direction = vec3(0., 0., 0);
uniform vec3 _light_color : source_color = vec3(1.0, 1.0, .735);
group_uniforms;


group_uniforms general_uniforms;
uniform bool flat_terrain_normals = false;
uniform float distant_normal_scale : hint_range(1.0, 10.0, 0.1) = 2.0;
uniform float blend_sharpness : hint_range(0, 1) = 0.5;
group_uniforms;


group_uniforms mipmaps;
uniform float bias_distance : hint_range(0.0, 16384.0, 0.1) = 512.0;
uniform float mipmap_bias : hint_range(0.5, 1.5, 0.01) = 1.0;
uniform float depth_blur : hint_range(0.0, 35.0, 0.1) = 0.0;
group_uniforms;




struct material {
 vec4 albedo_height;
 vec4 normal_rough;
 float normal_map_depth;
 float ao;
 float ao_affect;
 float total_weight;
};

varying vec3 v_vertex;
varying float v_vertex_xz_dist;
varying vec3 v_camera_pos;









ivec3 get_index_coord(const vec2 uv) {
 vec2 r_uv = round(uv);
 ivec2 pos = ivec2(floor(r_uv * _region_texel_size)) + (_region_map_size / 2);
 int bounds = int(uint(pos.x | pos.y) < uint(_region_map_size));
 int map_val = _region_map[pos.y * _region_map_size + pos.x];
 int raw_index = map_val - 1;
 
 int is_region = bounds * int(raw_index >= 0) * int(raw_index <  1024 );
 
 int is_dummy = bounds * int(map_val < 0);
 int layer_index = is_region * raw_index
 + is_dummy * (map_val - 1)
 - (1 - is_region - is_dummy);
 return ivec3(ivec2(mod(r_uv, _region_size)), layer_index);
}




vec3 get_index_uv(const vec2 uv2) {
 ivec2 pos = ivec2(floor(uv2)) + (_region_map_size / 2);
 int bounds = int(uint(pos.x | pos.y) < uint(_region_map_size));
 int map_val = _region_map[pos.y * _region_map_size + pos.x];
 int raw_index = map_val - 1;
 int is_region = bounds * int(raw_index >= 0) * int(raw_index <  1024 );
 int is_dummy = bounds * int(map_val < 0);
 int layer_index = is_region * raw_index
 + is_dummy * (map_val - 1)
 - (1 - is_region - is_dummy);
 return vec3(uv2 - _region_locations[layer_index], float(layer_index));
}

float interpolated_height(vec2 pos) {
 const vec2 offsets = vec2(0, 1);
 vec2 index_id = floor(pos);
 ivec3 index[4];
 index[0] = get_index_coord(index_id + offsets.xy);
 index[1] = get_index_coord(index_id + offsets.yy);
 index[2] = get_index_coord(index_id + offsets.yx);
 index[3] = get_index_coord(index_id + offsets.xx);
 float h0 = texelFetch(_height_maps, index[0], 0).r;
 float h1 = texelFetch(_height_maps, index[1], 0).r;
 float h2 = texelFetch(_height_maps, index[2], 0).r;
 float h3 = texelFetch(_height_maps, index[3], 0).r;
 vec2 f = fract(pos);
 vec2 i = 1.0 - f;
 vec4 w = vec4(i.x * f.y, f.x * f.y, f.x * i.y, i.x * i.y);
 float h = h0 * w[0] + h1 * w[1] + h2 * w[2] + h3 * w[3];
 return h;
}


bool is_none_bg(const vec2 uv) {
 ivec4 regions = ivec4(
 get_index_coord(uv - vec2(0.5, 0.0)).z,
 get_index_coord(uv - vec2(0.0, 0.5)).z,
 get_index_coord(uv + vec2(1.0, 0.0)).z,
 get_index_coord(uv + vec2(0.0, 1.0)).z);
 return any(equal(regions, ivec4(-1)));
}


void vertex() {
 
 v_camera_pos = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;

 
 v_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

 
 v_vertex_xz_dist = length(v_vertex.xz - _target_pos.xz);

 
 float scale = MODEL_MATRIX[0][0];
 float inv_scale = 1.0 / scale;
 float max_xz = max(abs(v_vertex.x - _target_pos.x), abs(v_vertex.z - _target_pos.z));
 float vertex_lerp = smoothstep(0.0, 1.0, (max_xz * inv_scale - _mesh_size - 4.0) / (_mesh_size - 4.0));
 vec2 vertex_fract = fract(VERTEX.xz * 0.5) * 2.0;
 
 vec2 shift = (scale < _vertex_spacing / _subdiv + 1e-6) ? 
 
 mix(vertex_fract, vec2(vertex_fract.x, -vertex_fract.y),
 round(fract(round(mod(v_vertex.z * inv_scale, 4.0)) *
 round(mod(v_vertex.x * inv_scale, 4.0)) * 0.25))) :
 
 vertex_fract * round((fract(v_vertex.xz * 0.25 * inv_scale) - 0.5) * 4.0);
 vec2 start_pos = v_vertex.xz * _vertex_density;
 vec2 end_pos = (v_vertex.xz - shift * scale) * _vertex_density;
 v_vertex.xz -= shift * scale * vertex_lerp;

 
 UV = v_vertex.xz * _vertex_density;

 
 UV2 = fma(UV, vec2(_region_texel_size), vec2(0.5 * _region_texel_size));

 
 ivec3 v_region = get_index_coord(start_pos);
 uint control = floatBitsToUint(texelFetch(_control_maps, v_region, 0)).r;
 bool hole =  bool(control >>2u & 0x1u) ;

 vec3 displacement = vec3(0.);
 
 if ( !(CAMERA_VISIBLE_LAYERS == _mouse_layer) && (hole
 || (_background_mode == 0u && is_none_bg(UV))
 )){
 v_vertex.x = 0. / 0.;
 } else {
 
 float h;
 
 
 if (scale < _vertex_spacing) {
 h = interpolated_height(UV);
 } else {
 ivec3 coord_a = get_index_coord(start_pos);
 ivec3 coord_b = get_index_coord(end_pos);
 h = mix(texelFetch(_height_maps, coord_a, 0).r, texelFetch(_height_maps, coord_b, 0).r, vertex_lerp);
 }

 v_vertex.y = h;
 }

 
 
 VERTEX = (VIEW_MATRIX * vec4(v_vertex + displacement, 1.0)).xyz;
 NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
 BINORMAL = normalize((MODELVIEW_MATRIX * vec4(BINORMAL, 0.0)).xyz);
 TANGENT = normalize((MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz);
}





float random(in vec2 xy) {
 return fract(sin(dot(xy, vec2(12.9898, 78.233))) * 43758.5453);
}

vec2 rotate_vec2(const vec2 v, const vec2 cs) {
 return vec2(fma(cs.x, v.x, cs.y * v.y), fma(cs.x, v.y, -cs.y * v.x));
}


void accumulate_material(vec3 base_ddx, vec3 base_ddy, const mat3 TNB, const float weight, const ivec3 index,
 const uint control, const vec2 texture_weight, const ivec2 texture_id, const vec3 i_normal,
 float h, inout material mat) {

 
 vec3 i_vertex = v_vertex;

 
 float control_scale =  (0.9 - float(((control >>7u & 0x7u) + 3u) % 8u + 1u) * 0.1) ;
 base_ddx *= control_scale;
 base_ddy *= control_scale;
 i_vertex *= control_scale;
 h *= control_scale;

 
 vec2 i_pos = fma(_region_locations[index.z], vec2(_region_size), vec2(index.xy));
 i_pos *= _vertex_spacing * control_scale;

 
 vec2 i_uv = i_vertex.xz;
 vec4 i_dd = vec4(base_ddx.xz, base_ddy.xz);
 mat2 p_align = mat2(1.);

 
 float c_angle =  float(control >>10u & 0xFu) *  -0.392699081698724  ;
 vec2 c_cs_angle = vec2(cos(c_angle), sin(c_angle));
 i_uv = rotate_vec2(i_uv, c_cs_angle);
 i_pos = rotate_vec2(i_pos, c_cs_angle);

 
 float world_normal = 1.;
 
 
 
 float blend =  float(control >>14u & 0xFFu) *  0.003921568627450  ; 
 float sharpness = fma(60., blend_sharpness, 4.);


 
 if (blend < 1.0 
 ) {
 int id = texture_id[0];
 float id_w = texture_weight[0];
 float id_scale = _texture_uv_scale_array[id];
 vec4 id_dd = i_dd * id_scale;

 
 vec2 uv_center = floor(fma(i_pos, vec2(id_scale), vec2(0.5)));
 vec2 id_detile = fma(random(uv_center), 2.0, -1.0) * _texture_detile_array[id] * TAU;
 vec2 id_cs_angle = vec2(cos(id_detile.x), sin(id_detile.x));
 
 vec2 id_uv = rotate_vec2(fma(i_uv, vec2(id_scale), -uv_center), id_cs_angle) + uv_center + id_detile.y - 0.5;
 
 
 id_cs_angle = vec2(
 fma(id_cs_angle.x, c_cs_angle.x, -id_cs_angle.y * c_cs_angle.y),
 fma(id_cs_angle.y, c_cs_angle.x, id_cs_angle.x * c_cs_angle.y));
 
 id_dd.xy = rotate_vec2(id_dd.xy, id_cs_angle);
 id_dd.zw = rotate_vec2(id_dd.zw, id_cs_angle);

 vec4 alb = textureGrad(_texture_array_albedo, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw);
 vec4 nrm = textureGrad(_texture_array_normal, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw);
 alb.rgb *= _texture_color_array[id].rgb;
 nrm.a = clamp(nrm.a + _texture_roughness_mod_array[id], 0., 1.);
 
 nrm.xyz = fma(nrm.xzy, vec3(2.0), vec3(-1.0));
 float ao = length(nrm.xyz) * 2.0 - 1.0;
 ao = mix(ao * ao * _texture_ao_strength_array[id] + 1.0 - _texture_ao_strength_array[id], 1.0, alb.a * alb.a);
 nrm.xyz = normalize(nrm.xyz);
 nrm.xz = rotate_vec2(nrm.xz, id_cs_angle) * p_align;

 world_normal =  fma(TNB[0], vec3(nrm.x), fma(TNB[2], vec3(nrm.z), TNB[1] * vec3(nrm.y))) .y;

 float id_weight = exp2(sharpness * log2(weight + id_w + alb.a)) * weight;
 mat.albedo_height = fma(alb, vec4(id_weight), mat.albedo_height);
 mat.normal_rough = fma(nrm, vec4(id_weight), mat.normal_rough);
 mat.normal_map_depth = fma(_texture_normal_depth_array[id], id_weight, mat.normal_map_depth);
 mat.ao = fma(ao, id_weight, mat.ao);
 mat.ao_affect = fma(_texture_ao_affect_array[id], id_weight, mat.ao_affect);
 mat.total_weight += id_weight;
 }

 
 if (blend > 0.0 && texture_id[1] != texture_id[0]
 ) {
 int id = texture_id[1];
 float id_w = texture_weight[1];
 float id_scale = _texture_uv_scale_array[id];
 vec4 id_dd = i_dd * id_scale;

 
 vec2 uv_center = floor(fma(i_pos, vec2(id_scale), vec2(0.5)));
 vec2 id_detile = fma(random(uv_center), 2.0, -1.0) * _texture_detile_array[id] * TAU;
 vec2 id_cs_angle = vec2(cos(id_detile.x), sin(id_detile.x));
 
 vec2 id_uv = rotate_vec2(fma(i_uv, vec2(id_scale), -uv_center), id_cs_angle) + uv_center + id_detile.y - 0.5;
 
 
 id_cs_angle = vec2(
 fma(id_cs_angle.x, c_cs_angle.x, -id_cs_angle.y * c_cs_angle.y),
 fma(id_cs_angle.y, c_cs_angle.x, id_cs_angle.x * c_cs_angle.y));
 
 id_dd.xy = rotate_vec2(id_dd.xy, id_cs_angle);
 id_dd.zw = rotate_vec2(id_dd.zw, id_cs_angle);

 vec4 alb = textureGrad(_texture_array_albedo, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw);
 vec4 nrm = textureGrad(_texture_array_normal, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw);
 alb.rgb *= _texture_color_array[id].rgb;
 nrm.a = clamp(nrm.a + _texture_roughness_mod_array[id], 0., 1.);
 
 nrm.xyz = fma(nrm.xzy, vec3(2.0), vec3(-1.0));
 float ao = length(nrm.xyz) * 2.0 - 1.0;
 ao = mix(ao * ao * _texture_ao_strength_array[id] + 1.0 - _texture_ao_strength_array[id], 1.0, alb.a * alb.a);
 nrm.xyz = normalize(nrm.xyz);
 nrm.xz = rotate_vec2(nrm.xz, id_cs_angle) * p_align;

 float id_weight = exp2(sharpness * log2(weight + id_w + alb.a * clamp(world_normal, 0., 1.))) * weight;
 mat.albedo_height = fma(alb, vec4(id_weight), mat.albedo_height);
 mat.normal_rough = fma(nrm, vec4(id_weight), mat.normal_rough);
 mat.normal_map_depth = fma(_texture_normal_depth_array[id], id_weight, mat.normal_map_depth);
 mat.ao = fma(ao, id_weight, mat.ao);
 mat.ao_affect = fma(_texture_ao_affect_array[id], id_weight, mat.ao_affect);
 mat.total_weight += id_weight;
 }
}



float get_height(const ivec3 index, const vec2 index_id, const vec2 offset) {
 float height = texelFetch(_height_maps, index, 0).r;
 return height;
}

float get_height(const vec2 index_id, const vec2 offset) {
 return get_height(get_index_coord(index_id + offset), index_id, offset);
}


void fragment() {
 
 vec2 uv = UV;
 vec2 uv2 = UV2;
 
 
 vec3 region_uv = get_index_uv(uv2);
 const vec3 offsets = vec3(0, 1, 2);
 vec2 index_id = floor(uv);
 vec2 weight = min(fract(uv), 1.0 - 1e-7);
 vec2 invert = 1.0 - weight;
 vec4 weights = vec4(
 invert.x * weight.y, 
 weight.x * weight.y, 
 weight.x * invert.y, 
 invert.x * invert.y 
 );

 ivec3 index[4];
 
 
 
 
 
 
 index[3] = get_index_coord(index_id + offsets.xx); 
 bool idx_fast = index[3].z >= 0 && max(index[3].x, index[3].y) < int(_region_size) - 2;
 if (idx_fast) {
 index[0] = index[3] + ivec3(0, 1, 0); 
 index[1] = index[3] + ivec3(1, 1, 0); 
 index[2] = index[3] + ivec3(1, 0, 0); 
 } else {
 index[0] = get_index_coord(index_id + offsets.xy);
 index[1] = get_index_coord(index_id + offsets.yy);
 index[2] = get_index_coord(index_id + offsets.yx);
 }
 vec4 color_map = region_uv.z > -1.0 ? textureLod(_color_maps, region_uv, 0.0) : vec4(1.0, 1.0, 1.0, 0.5);
 ivec2 lim = ivec2(int(_region_size) - 1);
 vec3 alb = vec3(0.0);
 vec3 nrm = vec3(0.0);
 float rough = 0.0;
 for (int k = 0; k < 4; k++) {
  ivec3 ci = ivec3(clamp(index[k].xy, ivec2(0), lim), max(index[k].z, 0));
  uint ctl = floatBitsToUint(texelFetch(_control_maps, ci, 0).r);
  int b_id = int(ctl >> 27u & 0x1Fu);
  int o_id = int(ctl >> 22u & 0x1Fu);
  float bl = float(ctl >> 14u & 0xFFu) * 0.003921568627450;
  vec2 uv_b = v_vertex.xz * _texture_uv_scale_array[b_id];
  vec2 uv_o = v_vertex.xz * _texture_uv_scale_array[o_id];
  vec4 a = mix(texture(_texture_array_albedo, vec3(uv_b, float(b_id))), texture(_texture_array_albedo, vec3(uv_o, float(o_id))), bl);
  vec4 n = texture(_texture_array_normal, vec3(uv_b, float(b_id)));
  alb += a.rgb * weights[k];
  nrm += n.rgb * weights[k];
  rough += n.a * weights[k];
 }
 ALBEDO = alb * color_map.rgb * 2.0;
 NORMAL_MAP = nrm;
 NORMAL_MAP_DEPTH = 1.0;
 ROUGHNESS = clamp(rough, 0.75, 1.0);
 SPECULAR = 0.2;
}
