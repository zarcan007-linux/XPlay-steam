local millennium = require("millennium")
local utils = require("utils")
local fs = require("fs")

local function is_linux()
    return package.config:sub(1, 1) == "/"
end

local function quote_shell(value)
    return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function trim(value)
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function tail(value)
    if #value <= 12000 then
        return value
    end
    return value:sub(#value - 11999)
end

local function config()
    local values, err = millennium.config.get_all()
    if type(values) ~= "table" then
        return {}, err or "Could not read plugin settings"
    end
    return values, nil
end

local function failure(message)
    return { ok = false, error = message }
end

local function cli_path()
    local values, err = config()
    if err then
        return nil, err
    end
    local path = values.xodus_cli
    if type(path) ~= "string" or trim(path) == "" then
        path = "xodus-cli"
    end
    if path:find("%z") then
        return nil, "The Xodus CLI path contains an invalid null byte"
    end
    return path
end

local function run_cli(arguments)
    if not is_linux() then
        return failure("Xodus integration is currently available only on Linux.")
    end

    local executable, err = cli_path()
    if not executable then
        return failure(err)
    end

    local command = { quote_shell(executable) }
    for _, argument in ipairs(arguments) do
        if type(argument) ~= "string" or argument:find("%z") then
            return failure("Invalid command argument")
        end
        command[#command + 1] = quote_shell(argument)
    end

    local output, status = utils.exec(table.concat(command, " ") .. " 2>&1")
    if output == nil then
        return failure(tostring(status or "Could not execute xodus-cli"))
    end
    if status ~= 0 then
        return {
            ok = false,
            error = "xodus-cli exited unsuccessfully (status " .. tostring(status) .. ")",
            output = tail(output),
            exit_status = status
        }
    end
    return { ok = true, output = tail(output), exit_status = status }
end

function get_status()
    local values, err = config()
    if err then
        return failure(err)
    end
    if not is_linux() then
        return {
            ok = true,
            supported = false,
            platform = "windows",
            message = "Xodus documents a Linux CLI workflow; Windows game installation and launching are not enabled."
        }
    end

    local executable = values.xodus_cli
    if type(executable) ~= "string" or trim(executable) == "" then
        executable = "xodus-cli"
    end
    local output, status = utils.exec(quote_shell(executable) .. " --version 2>&1")
    return {
        ok = true,
        supported = true,
        platform = "linux",
        xodus_cli = executable,
        wine_path = values.wine_path or "",
        library_path = values.library_path or "",
        available = output ~= nil and status == 0,
        version_output = output and trim(tail(output)) or "",
        check_status = status
    }
end

function save_settings(request)
    if type(request) ~= "table" then
        return failure("Expected a settings object")
    end

    for _, key in ipairs({ "xodus_cli", "wine_path", "library_path" }) do
        local value = request[key] or ""
        if type(value) ~= "string" or #value > 4096 or value:find("%z") then
            return failure("Invalid value for " .. key)
        end
        local saved, err = millennium.config.set(key, value)
        if not saved then
            return failure(err or "Could not save plugin settings")
        end
    end

    return { ok = true }
end

function start_xodus_login()
    return run_cli({ "login" })
end

function install_from_xbox(request)
    if not is_linux() then
        return failure("Xodus game installation is currently available only on Linux.")
    end
    if type(request) ~= "table" then
        return failure("Expected a product ID and destination path")
    end

    local product = request.product_id
    local destination = request.destination
    local valid_store_id = type(product) == "string" and #product >= 8
        and #product <= 64 and product:match("^[%w]+$")
    local valid_content_id = type(product) == "string" and #product == 36
        and product:match("^[%x][%x][%x][%x][%x][%x][%x][%x]%-[%x][%x][%x][%x]%-[%x][%x][%x][%x]%-[%x][%x][%x][%x]%-[%x][%x][%x][%x][%x][%x][%x][%x][%x][%x][%x][%x]$")
    if not valid_store_id and not valid_content_id then
        return failure("Enter a Microsoft Store product ID or content UUID")
    end
    if type(destination) ~= "string" or destination:sub(1, 1) ~= "/"
        or #destination > 4096 or destination:find("%z") then
        return failure("The install destination must be an absolute Linux path")
    end

    local created, create_err = fs.create_directories(destination)
    if created == nil then
        return failure(create_err or "Could not create the install directory")
    end
    if not fs.is_directory(destination) then
        return failure("The install destination is not a directory")
    end

    return run_cli({ "streaming", product, destination })
end

function launch_local_game(request)
    if not is_linux() then
        return failure("Xodus game launching is currently available only on Linux.")
    end
    if type(request) ~= "table" then
        return failure("Expected an install directory, Xodus Wine path, and executable")
    end

    local destination = request.destination
    local wine = request.wine_path
    local executable = request.executable
    if type(destination) ~= "string" or destination:sub(1, 1) ~= "/"
        or type(wine) ~= "string" or wine:sub(1, 1) ~= "/"
        or type(executable) ~= "string" or trim(executable) == ""
        or #destination > 4096 or #wine > 4096 or #executable > 4096
        or destination:find("%z") or wine:find("%z") or executable:find("%z") then
        return failure("Use absolute Linux paths and a non-empty package-relative executable path")
    end
    if not fs.is_file(wine) then
        return failure("The configured Xodus Wine executable does not exist")
    end
    if not fs.is_file(fs.join(destination, ".xodus-streaming.msixvc")) then
        return failure("This directory does not contain Xodus streaming package metadata")
    end

    return run_cli({ "run", destination, wine, "--exe", executable })
end

return {
    on_frontend_loaded = function()
        millennium.ready()
    end
}
