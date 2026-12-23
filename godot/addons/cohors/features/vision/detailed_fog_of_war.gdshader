shader_type spatial;
render_mode unshaded;

/**
Fog alpha (0..1) at the map's edge, where the outer fade-out margin begins.
*/
const float ALPHA_FROM_MARGIN_MIN = 0.8;
/**
Alpha (0..1) added across the outer margin; ALPHA_FROM_MARGIN_MIN + this = 1, so the fog is opaque at the margin's far side.
*/
const float ALPHA_FROM_MARGIN_SLOPE = 0.2;

/**
Color of fog
*/
uniform vec4 color : source_color = vec4(vec3(0.0), 1.0);
/**
Top-down fog texture from VisionManager.get_fog_image_texture(), one texel per vision cell: red channel 0 = unexplored, explored_alpha / 255 = explored, 1 = visible; texel (0, 0) sits at world origin on the x/z plane.
*/
uniform sampler2D world_visibility_texture : hint_default_white, filter_linear, repeat_disable;
/**
Side of one texel in world units (> 0): VisionManager.grid_cell_size, set by FogOfWarManager.
*/
uniform float world_units_per_texel = 1.0;
/**
Width in world units (>= 0) past the map's edge over which fog fades to opaque; 0 makes everything outside the map opaque.
*/
uniform float outer_margin_for_fade_out = 0.0;
/**
Debug only: draws the visibility texture in the screen's top-left corner and tints the rest of the fog red.
*/
uniform bool debug_texture_view = false;
/**
Side of the debug inset as a fraction of the screen (0..1), used when debug_texture_view is on.
*/
uniform float debug_texture_view_size = 0.2;
/**
Screen depth buffer (0..1), bound by Godot; used to rebuild each pixel's world position.
*/
uniform sampler2D depth_texture : hint_depth_texture;

void vertex()
{
  POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment()
{
  ALBEDO = color.rgb;
  if (debug_texture_view && UV.x <= debug_texture_view_size && UV.y <= debug_texture_view_size)
  {
    ALBEDO = textureLod(world_visibility_texture, vec2(UV * 5.0), 0.0).rgb;
  }
  else if (debug_texture_view) {
	ALBEDO = vec3(1.0, 0.0, 0.0);
  }

  ALPHA = 0.0;

  // depth is encoded on the first channel and is <0; 1>
  float depth = textureLod(depth_texture, SCREEN_UV, 0.0).x;
  // transform depth from <0; 1> value to corresponding point in projection space <-1,-1,0; 1,1,1>*
  // * note that projection space in Vulkan is different than in OpenGL
  vec3 normalized_device_coordinates = vec3(SCREEN_UV * 2.0 - 1.0, depth);
  // move depth point from projection space to world space
  // * note that INV_PROJECTION_MATRIX is broken atm. so, let's use inverse(PROJECTION_MATRIX)
  vec4 world_position =
      INV_VIEW_MATRIX * inverse(PROJECTION_MATRIX) * vec4(normalized_device_coordinates, 1.0);
  world_position.xyz /= world_position.w;

  if (depth == 1.0) // infinite depth (OpenGL only)
  {
    ALPHA = 1.0;
  }
  else
  {
    vec2 world_visibility_texture_size_scaled =
        vec2(textureSize(world_visibility_texture, 0)) * world_units_per_texel;
    vec2 world_visibility_texture_uv = world_position.xz / world_visibility_texture_size_scaled;
    if (world_visibility_texture_uv.x >= 0.0 && world_visibility_texture_uv.x <= 1.0 &&
        world_visibility_texture_uv.y >= 0.0 && world_visibility_texture_uv.y <= 1.0)
    {
      float transparency_from_world_visibility_texture = 0.0;
      transparency_from_world_visibility_texture =
          textureLod(world_visibility_texture, world_visibility_texture_uv, 0.0).r;
      ALPHA = max(ALPHA, 1.0 - transparency_from_world_visibility_texture);
    }
    else if (
        outer_margin_for_fade_out > 0.0 &&
        ((world_position.x < 0.0 && world_position.x >= -outer_margin_for_fade_out) ||
         (world_position.x > world_visibility_texture_size_scaled.x &&
          world_position.x <= world_visibility_texture_size_scaled.x + outer_margin_for_fade_out) ||
         (world_position.z < 0.0 && world_position.z >= -outer_margin_for_fade_out) ||
         (world_position.z > world_visibility_texture_size_scaled.y &&
          world_position.z <= world_visibility_texture_size_scaled.y + outer_margin_for_fade_out)))
    {
      float max_distance_from_boundary = 0.0 - world_position.x;
      max_distance_from_boundary = max(
          max_distance_from_boundary, world_position.x - world_visibility_texture_size_scaled.x);
      max_distance_from_boundary = max(max_distance_from_boundary, 0.0 - world_position.z);
      max_distance_from_boundary = max(
          max_distance_from_boundary, world_position.z - world_visibility_texture_size_scaled.y);
      float alpha_from_margin =
          smoothstep(0.0, outer_margin_for_fade_out, max_distance_from_boundary) * ALPHA_FROM_MARGIN_SLOPE + ALPHA_FROM_MARGIN_MIN;
      ALPHA = max(ALPHA, alpha_from_margin);

      float alpha_from_world_visibility_texture = 0.0;
      alpha_from_world_visibility_texture =
          1.0 - textureLod(world_visibility_texture, world_visibility_texture_uv, 0.0).r;
      ALPHA = max(ALPHA, alpha_from_world_visibility_texture);

      ALPHA = min(ALPHA, 1.0);
    }
    else
    {
      ALPHA = 1.0;
    }
  }

  if (debug_texture_view && UV.x <= debug_texture_view_size && UV.y <= debug_texture_view_size)
  {
    ALPHA = 1.0;
  }
}
