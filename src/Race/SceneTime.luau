-- Game.Start and the first controllable moment in the coffin occur on
-- different ticks. Time.timeSinceLevelLoad includes walking, the launch
-- and the whole win/defeat sequence, even when the race timer is stopped.
-- Direct-start fixtures skip the room. Their visual tracks use a local
-- origin, with nine animation ticks already elapsed for scene time.
local SceneTime={}

function SceneTime.level(sim)
	return (sim.sceneTime or sim.time+9/60)+(sim.finished or 0)
end

function SceneTime.animation(sim)
	return (sim.sceneTime or sim.time)+(sim.finished or 0)
end

return SceneTime
