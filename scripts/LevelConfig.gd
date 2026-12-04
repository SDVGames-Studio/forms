extends Node2D
## Applies the level configuration chosen before the level (issue #137).
##
## Attached to the root of every playable level; see GameConfig.

func _ready() -> void:
	GameConfig.apply(self)
	# Issue #367: the night regime is picked in the level
	# configuration menu and applied when the level starts.
	if GameConfig.night_regime:
		NightRegime.apply(self)
	# Issue #523: the spawn regime places the figures once the
	# configuration has trimmed and dressed them.
	# Issue #761: a LAN CLIENT never resolves its own layout — the
	# host's world broadcast carries the authoritative spawn spots
	# (applied by TurnController once it lands).
	if not (LanSession.in_match and not LanSession.is_host):
		SpawnRegime.apply(self)
