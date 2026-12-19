# Auvylet presentation system

Auvylet is an operation-focused native macOS utility. The notch owns overview, clipboard and instant module actions; the app window owns advanced configuration and deep inspection. The network meter is the only Auvylet menu bar item. UI refinements reuse the existing observable models and service actions. Storage, CLI commands, monitoring, launch-at-login and update installation remain outside this layer.

## Notch workspace

The primary interaction is a black panel attached to the top center of the notched display, with a top-center fallback on other displays. Compact wings reserve the actual hardware camera width. The resting surface grows to fit a queued notification banner, active progress or a transient volume/brightness HUD. Internet rates and network navigation are excluded from the notch; they belong to the menu bar and separate Control Center. Expanded content sits below the camera strip, with icon navigation, named accessibility labels, an unread badge, Pin and Close controls. Maximum expanded size is 980 × 570 points, constrained to the display. Lower corners are rounded and top shoulders join the screen edge.

Hover opens after 120 ms; leaving closes after 350 ms unless pinned, dragging files or presenting a modal. Escape closes; the configured global shortcut opens Clipboard with keyboard focus. Expansion uses a 280 ms ease-out and respects Reduce Motion. Closing removes the expanded SwiftUI subtree and releases clipboard/thumbnail caches. Native nonactivating NSPanel presentation preserves the user's previous app as the paste target.

Notch content uses white primary text, muted white secondary text and restrained mint/cyan/orange status accents over black and near-black surfaces. The supplied notch reference governs this surface. Existing advanced Control Center pages retain the material system documented below.

## Navigation

The persistent sidebar contains Overview, ClipBar, Battery, Caffeine, Network, Modules and Appearance. Module pages remain accessible even when their menu bar icons are hidden. Overview cards and menu HUD links navigate directly to the corresponding app page. Minimum window size is 960 × 680 points, with a default content size of 1180 × 820 points. The HUD is 360 points wide.

## Materials

`FluxGlass.swift` owns materials and semantic colors. The non-opaque app window uses a transparent title bar. Behind-window `NSVisualEffectView` materials sample the desktop: sidebar material for navigation, HUD material behind the detail canvas. Semantic tints live on content surfaces, keeping the large backdrop free of gradients that would redraw with live metrics.

Information panels use translucent system fills over the single window backdrop, an 18-point radius and a subtle specular rim. They do not add a separate blur layer per card. Controls use native macOS 26+ `glassEffect` and grouped `GlassEffectContainer` sampling; older systems use ultra-thin material, a top-leading specular border and a soft offset shadow. Reduce Transparency replaces translucent surfaces with opaque system backgrounds; Increase Contrast strengthens borders. Hover only brightens the panel rim, keeping its geometry aligned. Reduce Motion suppresses numeric transitions and symbol movement. Native system materials, rather than bitmap blur effects or continuously animated backgrounds, provide the glass.

## Semantic palette

| Purpose | Token | Base color |
| --- | --- | --- |
| Focus / system | crystal | #3B82F6 |
| Network | network | #0EA5E9 |
| Healthy battery / charge hold | battery | #10B981 |
| Caffeine | caffeine | #F97316 |
| Clipboard / text | clipboard | #6366F1 |
| Code | code | #14B8A6 |
| Images | image | #8B5CF6 |
| Active charging / files | amber | #F59E0B |
| Color clips | rose | #F43F5E |
| Destructive action | system red | Adaptive system red |

Use semantic accents in icon badges, chart lines, selected controls and status indicators. Foreground body text stays adaptive and high contrast. Do not spread full-strength gradients across reading surfaces. Clip colors are actual captured swatches; charts contain actual view-lifetime telemetry rather than illustrative history.

## Type and spacing

System rounded semibold titles and metrics pair with standard system body text. Page titles are 25 points, panel titles 14 points, body 12–13 points, metadata 9–11 points. Monospace is reserved for code, paths and measurements. All changing figures use tabular digits; supported systems use numeric content transitions. Panels use 16–20 points of inset, page gutters 24–26 points, and 14–18 point gaps. Interactive glass controls use 10–20 point radii, separate from information-panel radii.

## Clipboard

The full workspace contains a glass toolbar, a paginated metadata list and an inspector that expands from 260 to 360 points. Recent and Pinned retain strict query isolation. Type and size filters and all bulk selectors use the existing view model. The inspector loads one selected payload on a serial actor, cancels stale previews, limits very long displayed text, and downsamples image previews. It supports syntax-colored code, selectable text, file reveal, clickable URLs, image dimensions and color format copying. Original clip contents are preserved by Copy.

The menu HUD starts with five recent or pinned clips. Show all clips temporarily replaces its status cards with a scrollable history; Show less restores the overview. Expanded history loads metadata in 50-row pages as the user scrolls and stays within the current display's available height. Copying a clip keeps the history open and preserves the browsing position.

## Resource behavior

UI sparklines retain at most 48 existing speed samples per visible surface. The RAM badge uses the kernel physical footprint, including compressed memory, instead of resident pages shared with frameworks. Each dashboard card observes its own data; the five-second RAM refresh is isolated in the badge. Numeric text does not inject implicit animations into every update. The window detaches its hosting controller when closed, minimized or fully occluded and reconstructs it on return. Clipboard keyboard routing holds a weak window reference. After UI teardown, thumbnail/SQLite caches are cleared and unused malloc pages are offered back to the allocator. The menu HUD initially fetches five metadata rows, then pages its own history on expansion without preloading the full workspace. Rich previews, materials and open-window rendering are not an assertion that the 20 MB idle target has been achieved.

Menu icon visibility remains independent from module enablement. Caffeine additionally requires an active session and uses an orange non-template symbol. The menu overview never activates the application; only explicit navigation to Control Center brings the app forward. Each presentation measures its new hosting view before positioning, and preferred content sizing keeps the popover attached to its menu bar anchor as content changes.

## Responsive geometry

Overview, HUD telemetry, bandwidth summaries and paired battery details use FluxUniformGrid. It measures actual content, shares equal column widths and one maximum tile height, and places every tile with the same gap. Panels fill their proposed cell from inside the surface, so the glass border follows the full height. Overview headers and gutters align; both network rates share type size and column width. The detail canvas is centered with a maximum width of 1180 points. ClipBar uses the same 26-point page gutter and an adaptive inspector. Long links and file names are bounded in the preview; large text previews show up to 50,000 characters while Copy preserves the complete payload. Compact windows scroll vertically rather than hiding controls.
