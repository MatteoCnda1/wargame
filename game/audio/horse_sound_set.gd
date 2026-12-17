class_name HorseSoundSet
extends Resource
## The sounds of the horse lines (docs/TECH.md 5.12): they are unit sounds, so they are played by the CombatAudio hub in its
## own categories (voice for the calls, foley for the rest) with a low priority, and a combat voice always wins the slot.
## Built from assets/ambience/horses/ by tools/build_horse_set.py (game/data/audio/horse_sounds.tres).

## A breath blown through the nostrils (a calm horse and an uneasy one).
@export var snort: SoundRole
## The soft call of a calm horse.
@export var nicker: SoundRole
## The loud, high call of an agitated horse.
@export var neigh: SoundRole
## A hoof scraping the ground (a horse that waits).
@export var paw: SoundRole
## A hoof coming down hard (a horse that fidgets, or is afraid).
@export var stamp: SoundRole
## The jingle of the bit and the harness.
@export var tack: SoundRole


## The kinds, in the order of the weights of AmbienceSettings.horse_*_weights.
const KINDS: Array[StringName] = [&"snort", &"nicker", &"neigh", &"paw", &"stamp", &"tack"]


func role(kind: StringName) -> SoundRole:
	return get(kind) as SoundRole
