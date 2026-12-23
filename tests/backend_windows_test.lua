local calls = {}
local store_install_success = true
local entitlement_check_success = true
local entitlement_supported = true
local powershell_calls = 0
local powershell_launch_success = true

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
            if command:find('"entitlement" "--help"', 1, true) then
                if entitlement_supported then
                    return "Usage: xodus-cli.exe entitlement <PRODUCT>", 0
                end
                return "error: unrecognized subcommand 'entitlement'", 2
            end
            if command:find('"entitlement" "9NABC1234567"', 1, true) and not entitlement_check_success then
                return "Xbox package access was not confirmed", 1
            end
            if command:find('"winget.exe"', 1, true) then
                if store_install_success then
                    return "Microsoft Store install succeeded", 0
                end
                return "Microsoft Store install failed", 1
            end
            if command:find("-EncodedCommand", 1, true) then
                assert(not command:find("Get-StartApps", 1, true))
                powershell_calls = powershell_calls + 1
                if powershell_calls == 1 then
                    return '[{"Name":"Example Game","AppID":"Example.Package!Game"}]', 0
                end
                if powershell_launch_success then
                    return "Windows app launch started", 0
                end
                return "AppUserModelID is not installed", 1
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
        join = function(left, right)
            return left .. "\\" .. right
        end
    }
end

dofile("backend/main.lua")

local status = get_status()
assert(status.ok and status.supported and status.available)
assert(status.platform == "windows" and not status.launch_supported and status.entitlement_supported)
assert(status.xodus_cli == "C:\\Program Files (x86)\\Steam\\millennium\\plugins\\xplay-steam\\backend\\bin\\xodus-cli.exe")
assert(calls[1] == '""C:\\Program Files (x86)\\Steam\\millennium\\plugins\\xplay-steam\\backend\\bin\\xodus-cli.exe" --version 2>&1"')
assert(calls[2] == '""C:\\Program Files (x86)\\Steam\\millennium\\plugins\\xplay-steam\\backend\\bin\\xodus-cli.exe" "entitlement" "--help" 2>&1"')

local before_login = #calls
assert(start_xodus_login().ok)
assert(#calls == before_login + 1)
assert(calls[#calls] == '""C:\\Program Files (x86)\\Steam\\millennium\\plugins\\xplay-steam\\backend\\bin\\xodus-cli.exe" "login" 2>&1"')

local installed = install_from_xbox({ product_id = "9NABC1234567" })
assert(installed.ok)
assert(calls[#calls - 1] == '""C:\\Program Files (x86)\\Steam\\millennium\\plugins\\xplay-steam\\backend\\bin\\xodus-cli.exe" "entitlement" "9NABC1234567" 2>&1"')
assert(calls[#calls] == '""winget.exe" "install" "--id" "9NABC1234567" "--source" "msstore" "--exact" "--accept-source-agreements" "--accept-package-agreements" 2>&1"')

local before_unsafe = #calls
local unsafe = install_from_xbox({
    product_id = "9NABC; touch /tmp/xplay-test",
    destination = "C:\\Xbox & Games"
})
assert(not unsafe.ok and #calls == before_unsafe)

entitlement_check_success = false
local before_denied = #calls
local denied = install_from_xbox({ product_id = "9NABC1234567" })
assert(not denied.ok and #calls == before_denied + 1)
assert(not calls[#calls]:find('"winget.exe"', 1, true))
entitlement_check_success = true

store_install_success = false
local failed_install = install_from_xbox({ product_id = "9NABC1234567" })
assert(not failed_install.ok and failed_install.exit_status == 1)

local before_launch = #calls
local apps = list_windows_store_apps()
assert(apps.ok and apps.output:find("Example.Package!Game", 1, true))
assert(#calls == before_launch + 1)
assert(calls[#calls]:find(
    "RwBlAHQALQBTAHQAYQByAHQAQQBwAHAAcwAgAHwAIABTAG8AcgB0AC0ATwBiAGoAZQBjAHQAIABOAGEAbQBlACAAfAAgAFMAZQBsAGUAYwB0AC0ATwBiAGoAZQBjAHQAIABOAGEAbQBlACwAIABBAHAAcABJAEQAIAB8ACAAQwBvAG4AdgBlAHIAdABUAG8ALQBKAHMAbwBuACAALQBDAG8AbQBwAHIAZQBzAHMA",
    1,
    true
))

before_launch = #calls
local launch = launch_windows_store_game({
    app_user_model_id = "Some.Package_Family!Game"
})
assert(launch.ok and #calls == before_launch + 1)
assert(calls[#calls]:find("-EncodedCommand", 1, true))
assert(not calls[#calls]:find("Some.Package_Family!Game", 1, true))

local before_bad_launch = #calls
local unsafe_launch = launch_windows_store_game({
    app_user_model_id = 'Game"; & whoami'
})
assert(not unsafe_launch.ok and #calls == before_bad_launch)

local before_missing_launch = #calls
powershell_launch_success = false
local missing_launch = launch_windows_store_game({
    app_user_model_id = "Example.Package!Missing"
})
assert(not missing_launch.ok and #calls == before_missing_launch + 1)

entitlement_supported = false
local unsupported_status = get_status()
assert(not unsupported_status.entitlement_supported)

print("Windows backend command-validation tests passed.")
