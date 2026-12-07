// GNOME Shell 40, running in the desktop user's process.
const {GIRepository, Meta} = imports.gi;
const Main = imports.ui.main;
let capture;
let modeSignal = 0;

function updateSession() {
    if (Main.sessionMode.isLocked || Main.sessionMode.isGreeter) {
        capture.stop();
    } else if (!capture.start(global.display)) {
        log('PLANK Native10 could not open its local capture endpoint');
    }
}

function enable() {
    if (Meta.is_wayland_compositor())
        return;
    GIRepository.Repository.prepend_search_path('/usr/lib64/plank/native10');
    capture = imports.gi.PlankCapture;
    modeSignal = Main.sessionMode.connect('updated', updateSession);
    updateSession();
}

function disable() {
    if (modeSignal)
        Main.sessionMode.disconnect(modeSignal);
    modeSignal = 0;
    if (capture)
        capture.stop();
    capture = null;
}
