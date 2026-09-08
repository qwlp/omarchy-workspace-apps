# Workspace Apps for Omarchy

An Omarchy Shell workspace switcher for Hyprland that adds application icons
and window previews to the standard workspace indicator.

## Features

- Shows numbered Hyprland workspaces with focused and occupied states
- Groups running windows by application on each workspace
- Resolves application icons from desktop entries
- Focuses an application's most recent window when its icon is clicked
- Shows a hoverable list when an application has multiple windows
- Supports horizontal and vertical Omarchy bars
- Uses the active Omarchy theme and sizing system

## Requirements

- Omarchy 4 with Omarchy Shell
- Hyprland
- Quickshell and the standard Omarchy Shell QML modules

There are no additional external dependencies.

## Installation

```bash
omarchy plugin add https://github.com/qwlp/omarchy-workspace-apps --enable
```

Disable the built-in workspace indicator to avoid showing duplicate workspace
widgets:

```bash
omarchy plugin disable omarchy.workspaces
```

If needed, place the widget in the bar's left section:

```bash
omarchy bar move io.github.qwlp.workspace-apps --section left
```

## Updating

Installed copies are Git checkouts. After a new version is pushed to the
repository, users can update this plugin with:

```bash
omarchy plugin update io.github.qwlp.workspace-apps
```

## Removal

```bash
omarchy plugin remove io.github.qwlp.workspace-apps --yes
```

You can then restore the built-in workspace widget with:

```bash
omarchy plugin enable omarchy.workspaces left
```

## License

MIT
