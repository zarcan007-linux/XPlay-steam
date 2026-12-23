local millennium = require("millennium")
local utils = require("utils")
local fs = require("fs")

local function is_linux()
    return package.config:sub(1, 1) == "/"
end

local function is_windows()
    return package.config:sub(1, 1) == "\\"
end

local function quote_shell(value)
    return "'" .. value:gsub("'", "'\\''") .. "'"
end

local function quote_windows(value)
    for _, character in ipairs({ '"', "%", "!", "^", "&", "|", "<", ">", "\r", "\n" }) do
        if value:find(character, 1, true) then
            return nil
        end
    end
    local trailing_slashes = value:match("(\\+)$")
    if trailing_slashes then
        value = value:sub(1, #value - #trailing_slashes) .. trailing_slashes .. trailing_slashes
    end
    return '"' .. value .. '"'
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

local function default_cli_path()
    if is_windows() then
        local backend_path = utils.get_backend_path()
        if type(backend_path) == "string" and trim(backend_path) ~= "" then
            return fs.join(fs.join(backend_path, "bin"), "xodus-cli.exe")
        end
        return "xodus-cli.exe"
    end
    return "xodus-cli"
end

local function cli_path()
    local values, err = config()
    if err then
        return nil, err
    end
    local path = values.xodus_cli
    if type(path) ~= "string" or trim(path) == ""
        or (is_windows() and (path == "xodus-cli" or path == "xodus-cli.exe")) then
        path = default_cli_path()
    end
    if path:find("%z") then
        return nil, "The Xodus CLI path contains an invalid null byte"
    end
    return path
end

local function run_cli(arguments)
    if not is_linux() and not is_windows() then
        return failure("Xodus integration is available only on Linux and Windows.")
    end

    local executable, err = cli_path()
    if not executable then
        return failure(err)
    end

    local quote = is_windows() and quote_windows or quote_shell
    local quoted_executable = quote(executable)
    if not quoted_executable then
        return failure("The Xodus CLI path contains characters that cannot be safely passed to Windows Command Prompt")
    end
    local command = { quoted_executable }
    for _, argument in ipairs(arguments) do
        if type(argument) ~= "string" or argument:find("%z") then
            return failure("Invalid command argument")
        end
        local quoted_argument = quote(argument)
        if not quoted_argument then
            return failure("An argument contains characters that cannot be safely passed to Windows Command Prompt")
        end
        command[#command + 1] = quoted_argument
    end

    local command_line = table.concat(command, " ") .. " 2>&1"
    if is_windows() then
        command_line = '"' .. command_line .. '"'
    end
    local output, status = utils.exec(command_line)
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
    if not is_linux() and not is_windows() then
        return {
            ok = true,
            supported = false,
            platform = "unsupported",
            message = "Xodus integration is available only on Linux and Windows."
        }
    end

    local executable, path_err = cli_path()
    if not executable then
        return failure(path_err)
    end
    local quote = is_windows() and quote_windows or quote_shell
    local quoted_executable = quote(executable)
    if not quoted_executable then
        return failure("The Xodus CLI path contains characters that cannot be safely passed to Windows Command Prompt")
    end
    local command_line = quoted_executable .. " --version 2>&1"
    if is_windows() then
        command_line = '"' .. command_line .. '"'
    end
    local output, status = utils.exec(command_line)
    local launch_supported = is_linux()
    if is_windows() and quoted_executable then
        local help_command = quoted_executable .. ' "run" "--help" 2>&1'
        local help_output, help_status = utils.exec('"' .. help_command .. '"')
        launch_supported = help_output ~= nil and help_status == 0
            and help_output:find("--exe", 1, true) ~= nil
            and help_output:find("<WINE>", 1, true) == nil
    end
    return {
        ok = true,
        supported = true,
        platform = is_windows() and "windows" or "linux",
        xodus_cli = executable,
        wine_path = values.wine_path or "",
        library_path = values.library_path or "",
        available = output ~= nil and status == 0,
        launch_supported = launch_supported,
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
    if not is_linux() and not is_windows() then
        return failure("Xodus package download and extraction is available only on Linux and Windows.")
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
    local absolute_destination = type(destination) == "string" and (
        (is_linux() and destination:sub(1, 1) == "/")
        or (is_windows() and (
            destination:match("^[%a]:[\\/]") ~= nil
            or destination:match("^\\\\[^\\]+\\[^\\]+") ~= nil
        ))
    )
    if not absolute_destination or #destination > 4096 or destination:find("%z") then
        return failure("The package destination must be an absolute path for this platform")
    end
    if is_windows() and not quote_windows(destination) then
        return failure("The Windows destination contains characters that cannot be safely passed to Command Prompt")
    end

    local created, create_err = fs.create_directories(destination)
    if created == nil then
        return failure(create_err or "Could not create the install directory")
    end
    if not fs.is_directory(destination) then
        return failure("The install destination is not a directory")
    end

    local result = run_cli({ "streaming", product, destination })
    if not result.ok then
        return result
    end
    if not fs.is_file(fs.join(destination, ".xodus-streaming.msixvc")) then
        return failure("Xodus exited successfully without leaving its MSIXVC package metadata; the package may not have been extracted.")
    end
    return result
end

function launch_local_game(request)
    if type(request) ~= "table" then
        return failure("Expected an install directory and package-relative executable path")
    end

    local destination = request.destination
    local executable = request.executable
    local absolute_destination = type(destination) == "string" and (
        (is_linux() and destination:sub(1, 1) == "/")
        or (is_windows() and (
            destination:match("^[%a]:[\\/]") ~= nil
            or destination:match("^\\\\[^\\]+\\[^\\]+") ~= nil
        ))
    )
    if not absolute_destination or type(executable) ~= "string" or trim(executable) == ""
        or #destination > 4096 or #executable > 4096
        or destination:find("%z") or executable:find("%z") then
        return failure("Use an absolute install directory and a non-empty package-relative executable path")
    end
    if is_windows() then
        if not quote_windows(destination) or not quote_windows(executable) then
            return failure("The Windows game path contains characters that cannot be safely passed to Command Prompt")
        end
        for component in executable:gmatch("[^\\/]+") do
            if component == "." or component == ".." or component:find(":", 1, true) then
                return failure("The Windows executable must stay inside the game directory")
            end
        end
    elseif type(request.wine_path) ~= "string" or request.wine_path:sub(1, 1) ~= "/"
        or #request.wine_path > 4096 or request.wine_path:find("%z") then
        return failure("Use an absolute Linux Xodus Wine executable path")
    elseif not fs.is_file(request.wine_path) then
        return failure("The configured Xodus Wine executable does not exist")
    end
    if not fs.is_file(fs.join(destination, ".xodus-streaming.msixvc")) then
        return failure("This directory does not contain Xodus streaming package metadata")
    end

    if is_windows() then
        return run_cli({ "run", destination, "--exe", executable })
    end
    return run_cli({ "run", destination, request.wine_path, "--exe", executable })
end

return {
    on_frontend_loaded = function()
        millennium.ready()
    end
}
