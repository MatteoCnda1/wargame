class_name ForcedHeightProfile
extends SoldierBodyProfile
## For tests: every soldier is `forced_height` metres tall, whatever the seed (the same body profile otherwise).

var forced_height: float = 1.72


func height_for(_unit_id: int, _body_seed: int = 0) -> float:
	return forced_height
