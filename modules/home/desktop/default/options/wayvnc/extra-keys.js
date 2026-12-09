// A permanent strip of extra keys along the bottom of noVNC, like Termux's.
// It drives noVNC's own UI: keys go through UI.sendKey, which presses and
// releases them and returns focus to the screen, or to the on-screen keyboard
// when it is open. Modifiers work like sticky keys: one tap holds a modifier
// for the next key from anywhere (strip, physical or on-screen keyboard), a
// second tap locks it, and a third releases it.
import UI from "./app/ui.js";
import RFB from "./core/rfb.js";
import KeyTable from "./core/input/keysym.js";

// Icons drawn on a 24-unit grid with round 2-unit strokes (extra-keys.css).
// Ctrl, Alt, Tab, Esc and the keyboard come from Jon's Emacs tool bar
// (~/.config/emacs/assets/toolbar); the rest follow its style.
const icons = {
    control: `<circle cx="12" cy="12" r="6"/><path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2.1 2.1M16.3 16.3l2.1 2.1M18.4 5.6l-2.1 2.1M7.7 16.3l-2.1 2.1"/><g fill="currentColor" stroke="none"><circle cx="12" cy="2.3" r="1.6"/><circle cx="12" cy="21.7" r="1.6"/><circle cx="2.3" cy="12" r="1.6"/><circle cx="21.7" cy="12" r="1.6"/><circle cx="5.1" cy="5.1" r="1.6"/><circle cx="18.9" cy="18.9" r="1.6"/><circle cx="18.9" cy="5.1" r="1.6"/><circle cx="5.1" cy="18.9" r="1.6"/></g>`,
    meta: `<path d="M12 2.5 21.5 12 12 21.5 2.5 12Z"/><circle cx="12" cy="12" r="1" fill="currentColor"/>`,
    super: `<path d="M15 6v12a3 3 0 1 0 3-3H6a3 3 0 1 0 3 3V6a3 3 0 1 0-3 3h12a3 3 0 1 0-3-3"/>`,
    shift: `<path d="M12 3.5 3.5 12H8v8h8v-8h4.5Z"/>`,
    pan: `<path d="M12 2v20M2 12h20M9 5l3-3 3 3M9 19l3 3 3-3M5 9l-3 3 3 3M19 9l3 3-3 3"/>`,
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

// Sticky modifiers: off, once (held for the next key) or locked.
const modifiers = [];
function addModifier(icon, title, keysym, code) {
    const modifier = { keysym, code, state: "off" };
    const show = () => {
        modifier.button.classList.toggle("noVNC_extra_key_once", modifier.state === "once");
        modifier.button.classList.toggle("noVNC_selected", modifier.state === "locked");
        modifier.button.setAttribute("aria-pressed", modifier.state === "off" ? "false" : "true");
    };
    modifier.set = (state) => {
        if (UI.rfb && (state === "off") !== (modifier.state === "off")) {
            UI.sendKey(keysym, code, state !== "off");
        }
        modifier.state = state;
        show();
    };
    modifier.button = addButton(icon, `${title} (tap: next key, again: lock)`, () => {
        modifier.set({ off: "once", once: "locked", locked: "off" }[modifier.state]);
    });
    modifier.button.setAttribute("aria-pressed", "false");
    modifiers.push(modifier);
    return modifier.button;
}

// Release one-shot modifiers after the next key other than a modifier, from
// any source: every key reaches the server through RFB.sendKey.
const isModifier = (keysym) => (keysym >= 0xffe1 && keysym <= 0xffee) || keysym === 0xfe03;
const sendKey = RFB.prototype.sendKey;
RFB.prototype.sendKey = function (keysym, code, down) {
    sendKey.call(this, keysym, code, down);
    if (down === false && keysym && !isModifier(keysym)) {
        for (const modifier of modifiers) {
            if (modifier.state === "once") modifier.set("off");
        }
    }
};

// Switch noVNC's own scaling mode setting between local scaling and none,
// through its change handlers, so the settings panel and saved setting agree.
const resize = document.getElementById("noVNC_setting_resize");
const scale = addButton("scale", "Local scaling (toggle)", () => {
    resize.value = resize.value === "scale" ? "off" : "scale";
    resize.dispatchEvent(new Event("change"));
});
const showScale = () => scale.classList.toggle("noVNC_selected", resize.value === "scale");
resize.addEventListener("change", showScale);

// noVNC's viewport drag: while on, a drag pans a desktop larger than the
// window and a tap still clicks. noVNC offers it only while it clips the
// view (scaling off, which phones always clip) and enables it only when the
// desktop overflows; the strip button follows noVNC's own.
const dragSource = document.getElementById("noVNC_view_drag_button");
const pan = addButton("pan", "Pan the view (toggle)", () => UI.toggleViewDrag());
const showPan = () => {
    pan.hidden = dragSource.classList.contains("noVNC_hidden");
    pan.disabled = dragSource.disabled;
    pan.classList.toggle("noVNC_selected", dragSource.classList.contains("noVNC_selected"));
};
new MutationObserver(showPan).observe(dragSource, { attributeFilter: ["class", "disabled"] });
showPan();

const key = (icon, title, keysym, code) =>
    addButton(icon, title, () => UI.sendKey(keysym, code));

// noVNC's on-screen keyboard, shown only where noVNC offers it (touch).
const keyboard = addButton("keyboard", "Show keyboard", () => UI.toggleVirtualKeyboard());
keyboard.id = "noVNC_extra_keys_keyboard";
mirror(keyboard, "noVNC_keyboard_button");

bar.append(
    addModifier("super", "Super", KeyTable.XK_Super_L, "MetaLeft"),
    addModifier("control", "Ctrl", KeyTable.XK_Control_L, "ControlLeft"),
    addModifier("meta", "Alt", KeyTable.XK_Alt_L, "AltLeft"),
    addModifier("shift", "Shift", KeyTable.XK_Shift_L, "ShiftLeft"),
    key("left", "Left", KeyTable.XK_Left, "ArrowLeft"),
    key("right", "Right", KeyTable.XK_Right, "ArrowRight"),
    key("up", "Up", KeyTable.XK_Up, "ArrowUp"),
    key("down", "Down", KeyTable.XK_Down, "ArrowDown"),
    key("space", "Space", KeyTable.XK_space, "Space"),
    key("tab", "Tab", KeyTable.XK_Tab, "Tab"),
    key("escape", "Esc", KeyTable.XK_Escape, "Escape"),
    key("return", "Return", KeyTable.XK_Return, "Enter"),
    // View controls last, so the pan button coming and going moves no key.
    scale,
    pan,
    keyboard,
);

// Taps must not move focus: that would close the on-screen keyboard and stop
// the screen from taking the next physical key.
bar.addEventListener("mousedown", (event) => event.preventDefault());

// The server keeps a key held after the client goes, so let go of every held
// modifier, the strip's and noVNC's own Ctrl, Alt and Windows toggles, before
// a deliberate disconnect or leaving the page.
function releaseModifiers() {
    if (!UI.rfb) return;
    for (const modifier of modifiers) modifier.set("off");
    for (const [id, toggle] of [
        ["noVNC_toggle_ctrl_button", () => UI.toggleCtrl()],
        ["noVNC_toggle_alt_button", () => UI.toggleAlt()],
        ["noVNC_toggle_windows_button", () => UI.toggleWindows()],
    ]) {
        if (document.getElementById(id).classList.contains("noVNC_selected")) toggle();
    }
}
// Capture on the document runs before noVNC's own disconnect handler.
document.addEventListener("click", (event) => {
    if (event.target.closest("#noVNC_disconnect_button")) releaseModifiers();
}, true);
window.addEventListener("pagehide", releaseModifiers);

// Each connection starts with the strip's modifiers released, also on the
// server, in case an unplanned drop left one held.
let connected = false;
new MutationObserver(() => {
    const now = document.documentElement.classList.contains("noVNC_connected");
    if (now && !connected) {
        for (const modifier of modifiers) {
            UI.rfb.sendKey(modifier.keysym, modifier.code, false);
            modifier.state = "off";
            modifier.set("off"); // redraw only: it is off already
        }
        showScale();
    }
    connected = now;
}).observe(document.documentElement, { attributeFilter: ["class"] });

document.body.appendChild(bar);
