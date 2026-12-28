/// Asks before the browser closes or reloads the page while [unsaved] says
/// there is something to lose. Only a browser can be left that way.
void guardLeaving(bool Function() unsaved) {}
