-- Shared state: the current scene, and the way out.
--
-- Scenes are plain tables with :enter(...) and :update(). Each needs the
-- others only to switch to them, which is done by name through here so the
-- modules don't have to require each other in a circle.

local Game = {
    scene = nil,
    scenes = {},
    running = true,
    boosted = false,
}

function Game.register(name, scene)
    Game.scenes[name] = scene
end

function Game.switchTo(name, ...)
    local scene = Game.scenes[name]
    Game.scene = scene
    scene:enter(...)
end

function Game.quit()
    Game.running = false
end

-- Run the CPU flat out while dice are moving. The mini idles at a fraction of
-- its 80 MHz to save battery, which is right for menus and far too slow for
-- a dozen polygons a frame. Not every build exposes this, hence the check.
function Game.boost(on)
    if on == Game.boosted then return end
    Game.boosted = on
    if rb.schedule_cpu_boost then rb.schedule_cpu_boost(on) end
end

return Game
