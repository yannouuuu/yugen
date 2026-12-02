# Omarchy integration — [scottjones/omarchy-emacs](https://github.com/scottjones/omarchy-emacs)

## What this integration does

`omarchy-emacs` (AUR package) syncs Emacs with the theme and font of
[Omarchy](https://github.com/basecamp/omarchy):

- **Colors** — regenerated from `~/.local/state/omarchy/current/theme/omarchy-colors.el`
  on every `omarchy-theme-set`.
- **Font and size** — read from the terminal configuration (`ghostty`, `foot`,
  `kitty` or `alacritty`) and the Omarchy font settings.

## Installation (when Omarchy is detected)

The AUR package remains the source of truth:

```bash
yay -S omarchy-emacs
omarchy-emacs-setup      # shim omarchy.el, theme and hooks (no sudo)
```

`install.sh` runs `omarchy-emacs-setup` automatically when the command is
available — in both modes, since it only writes inside `$HOME`. In system mode,
`install.sh` also installs Emacs (`emacs-wayland` on Omarchy) when it is
missing. `omarchy-install-emacs` additionally enables the systemd service and
is left to the user:

```bash
omarchy-install-emacs    # emacs-wayland + systemd service
```

The fallback clone in `~/.local/share/yugen/omarchy-emacs` serves as
reference documentation — the AUR package remains the source of truth.

> **User mode (`--no-sudo`).** The AUR package cannot be installed without an
> administrator. If `omarchy-emacs-setup` is already present (it ships with
> Omarchy), `install.sh` runs it to restore the shim, theme and hooks. Otherwise
> it only clones the reference repository and `doom/config.el` falls back to the
> standalone yugen theme. Ask your admin for `yay -S omarchy-emacs` if you want
> the live theme/font hooks.

## Coexistence with Doom

This repo installs Doom in `~/.config/emacs`. The Omarchy integration installs
its managed files (`omarchy.el`, `themes/omarchy-theme.el`) in the same
location. The convention adopted:

- **Never touch** Doom's `init.el`.
- `doom/config.el` adds the current theme directory
  (`~/.local/state/omarchy/current/theme`, so `omarchy-colors` is available) to
  `load-path`, adds `~/.config/emacs/themes/` to `custom-theme-load-path`, and
  sets `doom-theme` to `omarchy` when the generated theme exists.
- When the shim is present, it is loaded after Doom's init so the Omarchy font
  and theme are applied after `doom-font`; the `theme-set` / `font-set` hooks
  then reload Emacs live.
- If the generated theme (or `omarchy-colors`) is missing, the standalone rose
  theme (`doom-nord-light` + filter) is used instead. If only the shim is
  missing, the theme still loads but the live theme/font hooks are absent.

## Troubleshooting

```bash
omarchy-emacs-setup                # regenerate shim, theme and hooks
omarchy-restart-emacs              # reload theme + font
systemctl --user restart emacs.service
```

If the theme stays on `doom-nord-light`, check that
`~/.config/emacs/themes/omarchy-theme.el` exists and that
`~/.config/doom/.yugen-env` contains `YUGEN_ENV="omarchy"`.
