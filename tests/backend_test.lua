local calls = {}
local saved = {}
local created_path
local package_metadata = true

package.preload.millennium = function()
    return {
        config = {
            get_all = function()
                return {
                    xodus_cli = "/tmp/xodus; echo injected",
                    wine_path = "/tmp/wine",
                    library_path = "/tmp/games"
                }
            end,
            set = function(key, value)
                saved[key] = value
                return true
            end
        },
        ready = function() end
    }
end

package.preload.utils = function()
    return {
        exec = function(command)
            calls[#calls + 1] = command
            return "Xodus CLI output", 0
        end
    }
end

package.preload.fs = function()
    return {
        create_directories = function(path)
            created_path = path
            return true
        end,
        is_directory = function()
            return true
        end,
        is_file = function(path)
            if path:find(".xodus-streaming.msixvc", 1, true) then
                return package_metadata
            end
            return true
        end,
        join = function(left, right)
            return left .. "/" .. right
        end
    }
end

local definition = dofile("backend/main.lua")
assert(type(definition.on_frontend_loaded) == "function")

local status = get_status()
assert(status.ok and status.available)
assert(status.platform == "linux")

local before_invalid = #calls
local invalid = install_from_xbox({
    product_id = "9NABC; touch /tmp/xplay-test",
    destination = "/tmp/xplay-game"
})
assert(not invalid.ok)
assert(#calls == before_invalid)

local destination = "/tmp/xplay's games"
local installed = install_from_xbox({
    product_id = "9NABC1234567",
    destination = destination
})
assert(installed.ok)
assert(created_path == destination)
assert(calls[#calls]:find("'/tmp/xodus; echo injected'", 1, true))
assert(calls[#calls]:find("'streaming' '9NABC1234567'", 1, true))
assert(calls[#calls]:find("'/tmp/xplay'\\''s games'", 1, true))

package_metadata = false
local before_missing_metadata = #calls
local missing_metadata = install_from_xbox({
    product_id = "9NABC1234567",
    destination = destination
})
assert(not missing_metadata.ok and #calls == before_missing_metadata + 1)
package_metadata = true

local launched = launch_local_game({
    destination = destination,
    wine_path = "/tmp/wine",
    executable = "Game/Binaries/Game.exe"
})
assert(launched.ok)
assert(calls[#calls]:find("'run'", 1, true))
assert(calls[#calls]:find("'--exe' 'Game/Binaries/Game.exe'", 1, true))

local saved_settings = save_settings({
    xodus_cli = "/usr/local/bin/xodus-cli",
    wine_path = "/opt/xodus-wine/bin/wine",
    library_path = "/games/xbox"
})
assert(saved_settings.ok)
assert(saved.wine_path == "/opt/xodus-wine/bin/wine")

print("Backend command validation tests passed.")
