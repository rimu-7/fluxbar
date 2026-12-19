# Notch productivity

Hover the notch and choose Shelf, Favorites, Notes or Timer. Clipboard, battery and Keep Awake continue using their existing models; these productivity tools save their own preferences locally.

## Shelf and screenshots

Drop files onto the notch or Shelf. The grid wraps and scrolls. Click to select one file, Command-click to add/remove selections, or Shift-click for a range. Dragging any selected file exports the entire selected group as file URLs. Quick Look, Copy, AirDrop, Move and Remove act on the selection. Move → Folder on Mac physically moves the files and reports conflicts instead of overwriting them.

Shelf folders organize references without changing files on disk. Use New folder, drop files onto a folder, or use Move to organize a selection. Right-click a folder to rename, color or remove it. Sort groups loose files by media/document type. Removing files or folders from Shelf keeps the originals.

Screenshot collection watches the folder configured by macOS Screenshot, falling back to Desktop. It imports new screenshots and screen recordings after FluxBar starts; existing captures are not backfilled. English capture filenames and the macOS screenshot metadata marker are recognized. Files from other capture tools without those markers can be dropped manually. Files and Folders permission may be needed for Desktop or a protected custom location; Shelf displays an access message when reading fails.

Collection scans on a background utility task every four seconds and skips overlapping scans. Disabling collection stops reads. Each scan examines at most 4,096 directory entries and shows a warning for larger folders. Use a dedicated screenshot folder for complete collection in that case. A file still being recorded can appear before recording completes; wait for recording to finish before sharing it.

References and file bookmarks are saved in this Mac's preferences. If an original file is moved, bookmarks may locate it; if a bookmark cannot resolve or the original is deleted, remove the stale reference and add it again. Shelf is not a backup.

## Favorites

Drop applications, files or folders into Favorites or choose Add. Click a favorite to open it; right-click to show it in Finder or remove the reference. Favorites remain across restarts.

## Quick note and Apple Notes

Typing saves the scratchpad locally immediately. Save to Notes creates a note in Apple Notes' default account; later saves update that same note. Auto-save to Apple Notes waits until typing pauses. Enable iCloud Notes in Apple Notes to sync the resulting note to other Apple devices. FluxBar itself does not upload note content.

Apple Notes requires Automation permission. macOS asks when Notes is first controlled; allow FluxBar → Notes in System Settings → Privacy & Security → Automation if needed. The app bundle must include an Apple events usage description. Denial, deleted Notes targets and other errors appear below the editor while the local scratchpad remains saved. Apple events use an eight-second timeout. The macOS permission prompt may still wait for your decision.

New saves the current scratchpad to Notes before clearing it, so the previous note remains there. A failed save keeps the current text. Edits made while a save is running are also kept.

## Timer and Pomodoro

Choose a preset or set hours and minutes. A label appears with the countdown and alarm. Pomodoro supports custom focus, short break, long break and sessions per long break. After an alarm, Stop alarm & start next session begins the next phase; sessions do not advance without confirmation.

Choose a built-in macOS sound or select an audio file. Custom audio repeats in full until stopped or snoozed. If the file cannot play, FluxBar reports the problem and uses a built-in fallback. Keep the chosen file in place.

Stop ends an ordinary timer. Snooze waits five minutes and rings again. Deadlines and ringing state survive app restarts, and elapsed time includes system sleep. FluxBar cannot ring while it is closed or while the Mac is asleep; an overdue timer rings when FluxBar next runs or the Mac wakes.
