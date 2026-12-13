class_name MapLayout
extends Resource
## Data describing a hand-designed map. TerrainBuilder turns it into heights and textures.

@export var map_name := ""
## Side of the square map in meters (1 px = 1 m). Must be a multiple of
## 2 x region_size: the map is centered on the origin and its corner must fall
## on the Terrain3D region grid.
@export var size := 1024
@export var region_size := 256
@export var seed := 1

@export_group("Base terrain")
@export var base_height := 20.0
@export var macro_amplitude := 8.0
@export var macro_frequency := 0.004
@export var detail_amplitude := 0.6
@export var detail_frequency := 0.04
## Hills rising along the map edges to close the play area.
@export var border_width := 70.0
@export var border_height := 30.0

@export_group("Features")
@export var plains: Array[MapZone] = []
## Noise multiplier inside plains (0 = flat).
@export_range(0.0, 1.0) var plain_flatness := 0.25
@export var hills: Array[MapHill] = []
@export var ridges: Array[MapRidge] = []
@export var river: MapRiver
@export var roads: Array[MapPath] = []
@export var forests: Array[MapZone] = []
@export var caves: Array[MapCave] = []
## Water erosion of the relief, before the river, roads and caves are cut in.
## None: no erosion.
@export var erosion: ErosionSettings

@export_group("Vegetation")
## Applied in order: earlier rules claim space first.
@export var vegetation: Array[ScatterRule] = []

@export_group("Texturing")
@export var rock_slope_start := 30.0
@export var rock_slope_full := 42.0
## Slope (degrees) where stones start to show through the grass.
@export var stony_slope_start := 22.0
## Erosion flow (0..1, log scale) above which a gully bed is covered with scree.
@export_range(0.0, 1.0) var gully_flow := 0.6
## Sediment thickness (m) from which a deposit is scree rather than soil.
@export var scree_deposit := 1.2
## Slope (degrees) from which deposits and gully beds show scree.
@export var scree_slope_start := 10.0
## Worn grass, damp soil, colour variation and material settings (see
## GroundStyle). None: the defaults of GroundStyle.
@export var ground: GroundStyle
## Kinds of GPU grass drawn on the map (one GrassField each, the first is the meadow).
@export var grass: Array[GrassSpecies] = []
## Distance from the map edge where navigation stops.
@export var nav_margin := 40.0
## Navigation mesh settings (agent size, cells), copied for each chunk.
@export var navmesh_template: NavigationMesh
## Side of a navigation chunk in meters: one chunk is the unit baked again
## when the ground changes.
@export var nav_chunk_size := 64.0
## Wading depth and other movement limits of foot soldiers.
@export var movement: MovementRules


func half_size() -> float:
	return size * 0.5
