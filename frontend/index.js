const PLUGIN_NAME = "xplay-steam";

function backend(method, payload) {
    const args = payload === undefined ? {} : { request: payload };
    return window.Millennium.callServerMethod(PLUGIN_NAME, method, args).then((value) => {
        if (typeof value === "string") {
            return JSON.parse(value);
        }
        return value;
    });
}

function Panel() {
    const React = window.SP_REACT;
    const h = React.createElement;
    const [settings, setSettings] = React.useState({
        xodus_cli: "xodus-cli",
        wine_path: "",
        library_path: ""
    });
    const [status, setStatus] = React.useState(null);
    const [productId, setProductId] = React.useState("");
    const [appUserModelId, setAppUserModelId] = React.useState("");
    const [installedApps, setInstalledApps] = React.useState([]);
    const [destination, setDestination] = React.useState("");
    const [executable, setExecutable] = React.useState("");
    const [busy, setBusy] = React.useState(false);
    const [message, setMessage] = React.useState("");
    const [output, setOutput] = React.useState("");

    const refresh = async () => {
        try {
            const result = await backend("get_status");
            setStatus(result);
            if (result?.xodus_cli !== undefined) {
                setSettings((current) => ({
                    ...current,
                    xodus_cli: result.xodus_cli,
                    wine_path: result.wine_path || "",
                    library_path: result.library_path || ""
                }));
            }
        } catch (error) {
            setMessage(`Could not check Xodus: ${String(error)}`);
        }
    };

    React.useEffect(() => {
        refresh();
    }, []);

    const runAction = async (label, method, payload) => {
        setBusy(true);
        setMessage(`${label} is running. Output will be shown when the operation exits.`);
        setOutput("");
        try {
            const result = await backend(method, payload);
            setMessage(result?.ok ? `${label} command completed.` : `${label} failed: ${result?.error || "Unknown error"}`);
            setOutput(result?.output || "");
            if (method === "list_windows_store_apps" && result?.ok) {
                try {
                    const parsed = JSON.parse(result.output || "[]");
                    const apps = Array.isArray(parsed) ? parsed : [parsed];
                    setInstalledApps(apps.filter((app) => app && typeof app.Name === "string" && typeof app.AppID === "string"));
                } catch (error) {
                    setMessage(`Could not parse the installed Windows app list: ${String(error)}`);
                }
            }
            if (method === "save_settings" && result?.ok) {
                await refresh();
            }
        } catch (error) {
            setMessage(`${label} failed: ${String(error)}`);
        } finally {
            setBusy(false);
        }
    };

    const field = (label, value, onChange, placeholder = "") =>
        h("label", { className: "xplay-field" },
            h("span", null, label),
            h("input", {
                className: "DialogInput",
                value,
                placeholder,
                onChange: (event) => onChange(event.target.value),
                spellCheck: false
            }));

    const button = (label, onClick, disabled = false) =>
        h("button", {
            className: "DialogButton",
            disabled: disabled || busy,
            onClick
        }, label);

    const section = (title, children) =>
        h("section", { className: "xplay-section" },
            h("h3", null, title),
            children);

    if (status?.supported === false) {
        return h("div", { className: "xplay-panel" },
            h("h2", null, "XPlay Steam"),
            h("p", null, status.message),
            h("p", { className: "xplay-note" }, "No game operations are enabled on this platform."));
    }

    return h("div", { className: "xplay-panel" },
        h("h2", null, "XPlay Steam"),
        h("p", { className: "xplay-note" },
            "Xodus handles Xbox account and access checks; Windows game deployment uses the Microsoft Store. Xbox access is never represented as a Steam purchase."),
        h("p", null, status?.available
            ? `Xodus CLI detected: ${status.version_output || status.xodus_cli}`
            : "Xodus CLI is not detected. Configure its command or install it first."),
        section("Xodus configuration", [
            field("CLI command or absolute path", settings.xodus_cli, (value) => setSettings({ ...settings, xodus_cli: value })),
            status?.platform === "linux" && field("Xodus Wine executable", settings.wine_path, (value) => setSettings({ ...settings, wine_path: value })),
            status?.platform === "linux" && field("Default library path (optional)", settings.library_path, (value) => setSettings({ ...settings, library_path: value })),
            button("Save settings", () => runAction("Saving settings", "save_settings", settings))
        ]),
        section("Microsoft account", [
            button("Open Xodus sign-in", () => runAction("Xodus sign-in", "start_xodus_login")),
            h("p", { className: "xplay-note" },
                "Sign-in is handled by the upstream Xodus CLI. Its current login command does not reliably report whether sign-in was completed or cancelled; verify the CLI result yourself.")
        ]),
        status?.platform === "windows" && section("Install with Microsoft Store and Gaming Services", [
            field("Microsoft Store product ID", productId, setProductId),
            button("Verify Xbox access and install", () => runAction("Microsoft Store installation", "install_from_xbox", {
                product_id: productId
            }), !status?.available || !status?.entitlement_supported || !productId)
        ]),
        status?.platform === "linux" && section("Stream Xbox package to local files", [
            field("Microsoft Store product ID or content UUID", productId, setProductId),
            field("Absolute Linux destination directory",
                destination || settings.library_path, setDestination, "/path/to/game"),
            button("Download and extract via Xodus", () => runAction("Xodus package extraction", "install_from_xbox", {
                product_id: productId,
                destination: destination || settings.library_path
            }), !status?.available || !productId || !(destination || settings.library_path))
        ]),
        status?.platform === "windows" && section("Launch an installed Xbox game", [
            button("Refresh installed apps", () => runAction("Installed Windows app list", "list_windows_store_apps")),
            h("label", { className: "xplay-field" },
                h("span", null, "Installed app"),
                h("select", {
                    className: "DialogInput",
                    value: appUserModelId,
                    onChange: (event) => setAppUserModelId(event.target.value)
                },
                h("option", { value: "" }, "Select an installed app"),
                ...installedApps.map((app) => h("option", { key: app.AppID, value: app.AppID }, app.Name)))),
            button("Launch installed game", () => runAction("Windows Store app launch", "launch_windows_store_game", {
                app_user_model_id: appUserModelId
            }), !appUserModelId)
        ]),
        status?.platform === "linux" && status?.launch_supported && section("Launch a local game with Xodus Wine", [
            field("Installed game directory", destination || settings.library_path, setDestination, "/path/to/game"),
            field("Package-relative executable path", executable, setExecutable, "Game.exe"),
            button("Launch via Xodus", () => runAction("Xodus launch", "launch_local_game", {
                destination: destination || settings.library_path,
                wine_path: settings.wine_path,
                executable
            }), !status?.available || !settings.wine_path
                || !executable || !(destination || settings.library_path))
        ]),
        message && h("p", { role: "status", className: "xplay-status" }, message),
        output && h("pre", { className: "xplay-output" }, output),
        h("p", { className: "xplay-note" },
            status?.platform === "windows"
                ? (status?.entitlement_supported
                    ? "Windows installation checks Xbox package access through Xodus, then asks WinGet's Microsoft Store source to install the Store product using Windows AppInstallManager. That is a real Store deployment, not Xodus file extraction. Refresh installed apps after installation, select the game, and launch its registered Windows app identity. A real-game end-to-end run is not yet verified."
                    : "The bundled Xodus CLI does not include the required entitlement-check command. Reinstall XPlay Steam with the current installer.")
                : "Xodus currently provides no live progress, pause/resume, cancellation, entitlement-type breakdown, or Steam library API. Package extraction and launch operations run synchronously and show output when Xodus exits."));
}

const React = window.SP_REACT;
const pluginModule = {
    default: async () => ({
        content: React.createElement(Panel),
        icon: React.createElement("span", { "aria-label": "XPlay Steam" }, "Xbox")
    })
};

(async () => {
    window.PLUGIN_LIST ||= {};
    window.PLUGIN_LIST[PLUGIN_NAME] ||= {};
    window.MILLENNIUM_SIDEBAR_NAVIGATION_PANELS ||= {};
    Object.assign(window.PLUGIN_LIST[PLUGIN_NAME], {
        ...pluginModule,
        __millennium_internal_plugin_name_do_not_use_or_change__: PLUGIN_NAME
    });
    const pluginProps = await pluginModule.default();
    if (pluginProps && pluginProps.content !== undefined && pluginProps.icon !== undefined) {
        window.MILLENNIUM_SIDEBAR_NAVIGATION_PANELS[PLUGIN_NAME] = pluginProps;
    }
    window.MILLENNIUM_BACKEND_IPC?.postMessage(1, { pluginName: PLUGIN_NAME });
})();
