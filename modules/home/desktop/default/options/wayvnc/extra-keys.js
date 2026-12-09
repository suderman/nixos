// A permanent strip of extra keys along the bottom of noVNC, like Termux's.
// It drives noVNC's own UI rather than the connection: Ctrl, Alt and Super
// are noVNC's sticky toggles, Shift is one more of the same kind, and the
// other keys go through UI.sendKey, which presses and releases the key and
// then returns focus to the screen, or to the on-screen keyboard when open.
import UI from "./app/ui.js";
import KeyTable from "./core/input/keysym.js";

const bar = document.createElement("div");
bar.id = "noVNC_extra_keys_bar";
bar.setAttribute("role", "toolbar");
bar.setAttribute("aria-label", "Extra keys");

function addButton(label, title, onPress) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "noVNC_extra_key";
    button.tabIndex = -1; // never take keyboard focus from the screen
    button.textContent = label;
    button.title = title;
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

mirror(addButton("Ctrl", "Control (toggle)", () => UI.toggleCtrl()),
       "noVNC_toggle_ctrl_button");
mirror(addButton("Alt", "Alt (toggle)", () => UI.toggleAlt()),
       "noVNC_toggle_alt_button");
mirror(addButton("Super", "Super (toggle)", () => UI.toggleWindows()),
       "noVNC_toggle_windows_button");

const shift = addButton("Shift", "Shift (toggle)", () => {
    const down = !shift.classList.contains("noVNC_selected");
    UI.sendKey(KeyTable.XK_Shift_L, "ShiftLeft", down);
    shift.classList.toggle("noVNC_selected", down);
});

for (const [label, title, keysym, code] of [
    ["←", "Left", KeyTable.XK_Left, "ArrowLeft"],
    ["→", "Right", KeyTable.XK_Right, "ArrowRight"],
    ["↑", "Up", KeyTable.XK_Up, "ArrowUp"],
    ["↓", "Down", KeyTable.XK_Down, "ArrowDown"],
    ["⏎", "Return", KeyTable.XK_Return, "Enter"],
    ["Tab", "Tab", KeyTable.XK_Tab, "Tab"],
    ["Esc", "Escape", KeyTable.XK_Escape, "Escape"],
]) {
    addButton(label, title, () => UI.sendKey(keysym, code));
}

// noVNC's on-screen keyboard, shown only where noVNC offers it (touch).
const keyboard = addButton("⌨", "Show keyboard", () => UI.toggleVirtualKeyboard());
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
