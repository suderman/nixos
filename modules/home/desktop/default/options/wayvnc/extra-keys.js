// A permanent strip of extra keys along the bottom of noVNC, like Termux's.
// It drives noVNC's own UI rather than the connection: Ctrl, Alt and Super
// are noVNC's sticky toggles, Shift is one more of the same kind, and the
// other keys go through UI.sendKey, which presses and releases the key and
// then returns focus to the screen, or to the on-screen keyboard when open.
import UI from "./app/ui.js";
import KeyTable from "./core/input/keysym.js";

// Icons drawn on a 24-unit grid with round 2-unit strokes (extra-keys.css).
// Ctrl, Alt, Tab, Esc and the keyboard come from Jon's Emacs tool bar
// (~/.config/emacs/assets/toolbar); the rest follow its style.
const icons = {
    control: `<circle cx="12" cy="12" r="6"/><path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M18.4 5.6l-2.1 2.1M7.7 16.3l-2.1 2.1"/><g fill="currentColor" stroke="none"><circle cx="12" cy="2.3" r="1.6"/><circle cx="12" cy="21.7" r="1.6"/><circle cx="2.3" cy="12" r="1.6"/><circle cx="21.7" cy="12" r="1.6"/><circle cx="5.1" cy="5.1" r="1.6"/><circle cx="18.9" cy="18.9" r="1.6"/><circle cx="18.9" cy="5.1" r="1.6"/><circle cx="5.1" cy="18.9" r="1.6"/></g>`,
    meta: `<path d="M12 2.5 21.5 12 12 21.5 2.5 12Z"/><circle cx="12" cy="12" r="1" fill="currentColor"/>`,
    super: `<path d="M15 6v12a3 3 0 1 0 3-3H6a3 3 0 1 0 3 3V6a3 3 0 1 0-3 3h12a3 3 0 1 0-3-3"/>`,
    shift: `<path d="M12 3.5 3.5 12H8v8h8v-8h4.5Z"/>`,
    scale: `<path d="M4 9V5a1 1 0 0 1 1-1h4M15 4h4a1 1 0 0 1 1 1v4M20 15v4a1 1 0 0 1-1 1h-4M9 20H5a1 1 0 0 1-1-1v-4"/><rect x="8" y="8" width="8" height="8" rx="1"/>`,
    left: `<path d="M16.5 5.5v13L7 12Z" fill="currentColor"/>`,
    right: `<path d="M7.5 5.5v13L17 12Z" fill="currentColor"/>`,
    up: `<path d="M5.5 16.5h13L12 7Z" fill="currentColor"/>`,
    down: `<path d="M5.5 7.5h13L12 17Z" fill="currentColor"/>`,
    return: `<path d="M20 5v7a3 3 0 0 1-3 3H5"/><path d="m9 11-4 4 4 4"/>`,
    space: `<path d="M3.5 10v4.5a1 1 0 0 0 1 1h15a1 1 0 0 0 1-1V10"/>`,
    tab: `<path d="m5 6 6 6-6 6M18 5v14"/>`,
    escape: `<path d="M4 12a8 8 0 1 0 8-8M10.5 10.5 3.5 3.5M3.5 8.5v-5h5"/>`,
    keyboard: `<rect x="2" y="5" width="20" height="14" rx="2"/><path d="M6 9h.01M10 9h.01M14 9h.01M18 9h.01M6 12.5h.01M10 12.5h.01M14 12.5h.01M18 12.5h.01M8 16h8"/>`,
};

const bar = document.createElement("div");
bar.id = "noVNC_extra_keys_bar";
bar.setAttribute("role", "toolbar");
bar.setAttribute("aria-label", "Extra keys");

function addButton(icon, title, onPress) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "noVNC_extra_key";
    button.tabIndex = -1; // never take keyboard focus from the screen
    button.innerHTML = `<svg viewBox="0 0 24 24" aria-hidden="true">${icons[icon]}</svg>`;
    button.title = title;
    button.setAttribute("aria-label", title);
    button.addEventListener("click", () => {
        if (UI.rfb) onPress();
    });
    bar.appendChild(button);
    return button;
}

// Light up a strip button whenever noVNC's own button is selected.
function mirror(button, sourceId) {
    const source = document.getElementById(sourceId);
    const update = () => button.classList.toggle(
        "noVNC_selected", source.classList.contains("noVNC_selected"));
    new MutationObserver(update).observe(source, { attributeFilter: ["class"] });
    update();
}

mirror(addButton("control", "Ctrl (toggle)", () => UI.toggleCtrl()),
       "noVNC_toggle_ctrl_button");
mirror(addButton("meta", "Alt (toggle)", () => UI.toggleAlt()),
       "noVNC_toggle_alt_button");
mirror(addButton("super", "Super (toggle)", () => UI.toggleWindows()),
       "noVNC_toggle_windows_button");

const shift = addButton("shift", "Shift (toggle)", () => {
    const down = !shift.classList.contains("noVNC_selected");
    UI.sendKey(KeyTable.XK_Shift_L, "ShiftLeft", down);
    shift.classList.toggle("noVNC_selected", down);
});

// Switch noVNC's own scaling mode setting between local scaling and none,
// through its change handlers, so the settings panel and saved setting agree.
const resize = document.getElementById("noVNC_setting_resize");
const scale = addButton("scale", "Local scaling (toggle)", () => {
    resize.value = resize.value === "scale" ? "off" : "scale";
    resize.dispatchEvent(new Event("change"));
});
const showScale = () => scale.classList.toggle("noVNC_selected", resize.value === "scale");
resize.addEventListener("change", showScale);
new MutationObserver(showScale).observe(document.documentElement, { attributeFilter: ["class"] });

for (const [icon, title, keysym, code] of [
    ["left", "Left", KeyTable.XK_Left, "ArrowLeft"],
    ["right", "Right", KeyTable.XK_Right, "ArrowRight"],
    ["up", "Up", KeyTable.XK_Up, "ArrowUp"],
    ["down", "Down", KeyTable.XK_Down, "ArrowDown"],
    ["return", "Return", KeyTable.XK_Return, "Enter"],
    ["space", "Space", KeyTable.XK_space, "Space"],
    ["tab", "Tab", KeyTable.XK_Tab, "Tab"],
    ["escape", "Esc", KeyTable.XK_Escape, "Escape"],
]) {
    addButton(icon, title, () => UI.sendKey(keysym, code));
}

// noVNC's on-screen keyboard, shown only where noVNC offers it (touch).
const keyboard = addButton("keyboard", "Show keyboard", () => UI.toggleVirtualKeyboard());
keyboard.id = "noVNC_extra_keys_keyboard";
mirror(keyboard, "noVNC_keyboard_button");

// Taps must not move focus: that would close the on-screen keyboard and stop
// the screen from taking the next physical key.
bar.addEventListener("mousedown", (event) => event.preventDefault());

// The server keeps a key held after the client goes, so let go of every
// toggled modifier before a deliberate disconnect or leaving the page. After
// an unplanned drop the toggles stay lit, as in plain noVNC, and tapping one
// after reconnecting releases it.
function releaseModifiers() {
    if (!UI.rfb) return;
    for (const [id, toggle] of [
        ["noVNC_toggle_ctrl_button", () => UI.toggleCtrl()],
        ["noVNC_toggle_alt_button", () => UI.toggleAlt()],
        ["noVNC_toggle_windows_button", () => UI.toggleWindows()],
    ]) {
        if (document.getElementById(id).classList.contains("noVNC_selected")) toggle();
    }
    if (shift.classList.contains("noVNC_selected")) {
        UI.sendKey(KeyTable.XK_Shift_L, "ShiftLeft", false);
        shift.classList.remove("noVNC_selected");
    }
}
// Capture on the document runs before noVNC's own disconnect handler.
document.addEventListener("click", (event) => {
    if (event.target.closest("#noVNC_disconnect_button")) releaseModifiers();
}, true);
window.addEventListener("pagehide", releaseModifiers);

document.body.appendChild(bar);
