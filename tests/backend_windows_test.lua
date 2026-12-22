local calls = {}
local created_path
local package_metadata = true
local produce_package = true

package.config = "\\\n;\n?\n!\n-"

package.preload.millennium = function()
    return {
        config = {
            get_all = function()
                return {
                    xodus_cli = "",
                    wine_path = "",
                    library_path = ""
                }
            end,
            set = function()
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
            if command:find('"streaming"', 1, true) and produce_package then
                package_metadata = true
            end
            return "Xodus CLI output", 0
        end,
        get_backend_path = function()
            return "C:\\Program Files (x86)\\Steam\\millennium\\plugins\\xplay-steam\\backend"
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
            return left .. "\\" .. right
        end
    }
end

dofile("backend/main.lua")

local status = get_status()
assert(status.ok and status.supported and status.available)
assert(status.platform == "windows" and not status.launch_supported)
assert(status.xodus_cli == "C:\\Program Files (x86)\\Steam\\millennium\\plugins\\xplay-steam\\backend\\bin\\xodus-cli.exe")
assert(calls[1] == '""C:\\Program Files (x86)\\Steam\\millennium\\plugins\\xplay-steam\\backend\\bin\\xodus-cli.exe" --version 2>&1"')

local before_login = #calls
assert(start_xodus_login().ok)
assert(#calls == before_login + 1)
assert(calls[#calls] == '""C:\\Program Files (x86)\\Steam\\millennium\\plugins\\xplay-steam\\backend\\bin\\xodus-cli.exe" "login" 2>&1"')

local destination = "C:\\Xbox Games\\Example"
local installed = install_from_xbox({
    product_id = "9NABC1234567",
    destination = destination
})
assert(installed.ok and created_path == destination)
assert(calls[#calls] == '""C:\\Program Files (x86)\\Steam\\millennium\\plugins\\xplay-steam\\backend\\bin\\xodus-cli.exe" "streaming" "9NABC1234567" "C:\\Xbox Games\\Example" 2>&1"')

package_metadata = false
produce_package = false
local before_missing_metadata = #calls
local missing_metadata = install_from_xbox({
    product_id = "9NABC1234567",
    destination = destination
})
assert(not missing_metadata.ok and #calls == before_missing_metadata + 1)
produce_package = true
package_metadata = true

local before_unsafe = #calls
local unsafe = install_from_xbox({
    product_id = "9NABC1234567",
    destination = "C:\\Xbox & Games"
})
assert(not unsafe.ok and #calls == before_unsafe and created_path == destination)

local before_launch = #calls
local launch = launch_local_game({
    destination = destination,
    wine_path = "C:\\wine.exe",
    executable = "Game.exe"
})
assert(not launch.ok and #calls == before_launch)

print("Windows backend command-validation tests passed.")
