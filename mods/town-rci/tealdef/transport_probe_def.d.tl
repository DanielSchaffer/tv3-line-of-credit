-- Types of the transport probe (test code, not shipped). Loaded through tealdef/all_def.tl.

global record TransportProbe
	--- Called from every `update` of the game script, paused or not. Never throws.
	tick : function(dt : number, state : GameScriptState<TownControlState>)
end
