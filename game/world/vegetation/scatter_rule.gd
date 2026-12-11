class_name ScatterRule
extends Resource
## Where and how densely a family of meshes (tree variants, bushes, rocks) is
## scattered over a map. VegetationScatter applies the rules in order; earlier
## rules claim space first.

@export var rule_name := ""
## Variants picked at random. Each scene holds <Name>LOD0..N mesh children (the
## layout Terrain3D's instancer expects). Root metadata used when present:
## trunk_radius and bole_height (meters, unscaled) for collision. Without them
## (rocks), a cylinder inside the LOD0 bounding box is used.
@export var scenes: Array[PackedScene] = []
@export var scale_min := 0.85
@export var scale_max := 1.15

@export_group("Density")
## Instances per hectare inside forest zones (scaled by the zone mask).
@export var forest_density := 0.0
## Instances per hectare outside forest zones.
@export var open_density := 0.0
## Instances per hectare in the band between the playable area and the map edge.
@export var border_density := 0.0
## 0: open instances spread evenly. 1: they gather in copses (noise driven).
@export_range(0.0, 1.0) var clustering := 0.5
## Same idea inside forest zones, with tufts about 10 m across (ferns, undergrowth).
## 0 keeps the forest density even, as for trees.
@export_range(0.0, 1.0) var forest_clustering := 0.0
## Minimum distance to any other scattered instance, in meters.
@export var spacing := 4.0

@export_group("Placement")
## Terrain height band (meters) with a soft edge of `altitude_fade`.
@export var altitude_min := -1000.0
@export var altitude_max := 1000.0
@export var altitude_fade := 6.0
## Steepest ground accepted, in degrees.
@export var slope_max := 30.0
## Gentlest ground accepted, in degrees (rocks that only lie on slopes).
@export var slope_min := 0.0
## Clearance from road edges and river banks, in meters.
@export var road_clearance := 3.0
@export var water_clearance := 4.0
## Distance kept from cave paths (entrances and tunnels), in meters.
@export var cave_clearance := 12.0
## How deep the base is pushed into the ground, in meters.
@export var sink := 0.15
## Share of the collision radius searched for the lowest ground under the
## base: 1 for trunks, which must not float on the downhill side; less for
## rocks, which may sink into a slope. 0 for things lying flat on the ground
## (dead branches): they rest at the height under their origin.
@export_range(0.0, 1.0) var footprint_scale := 1.0

@export_group("Rendering")
## Farthest distance (meters) at which each LOD is drawn; the last one is the
## view distance of the mesh.
@export var lod_ranges := PackedFloat32Array([40.0, 110.0, 650.0])
## Last LOD that casts shadows.
@export var last_shadow_lod := 2
## LOD whose mesh casts the shadows of the nearer LODs (cheaper shadows).
@export var shadow_impostor := 1
@export var fade_margin := 6.0

@export_group("Collision")
@export var collision := true
## Collision cylinder radius relative to the trunk radius at breast height.
@export var collision_radius_scale := 1.0
## Minimum collider height in meters, even when the mesh is shorter.
@export var collision_min_height := 1.0
## Keep placements inside the playable map margin.
@export var playable_only := false
## Favor the transition between open ground and forest over deep forest.
@export var forest_edge_only := false
