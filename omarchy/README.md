# Omarchy integration — [scottjones/omarchy-emacs](https://github.com/scottjones/omarchy-emacs)

## What this integration does

`omarchy-emacs` (AUR package) syncs Emacs with the theme and font of
[Omarchy](https://github.com/basecamp/omarchy):

- **Colors** — regenerated from `~/.local/state/omarchy/current/theme/omarchy-colors.el`
  on every `omarchy-theme-set`.
- **Font and size** — read from `waybar` / the default terminal config.

## Installation (performed by `install.sh` when Omarchy is detected)

```
yay -S omarchy-emacs
omarchy-install-emacs      # installs emacs-wayland + systemd hooks
```

The fallback clone in `~/.local/share/yugen/omarchy-emacs` serves as
reference documentation — the AUR package remains the source of truth.

> **User mode (`--no-sudo`).** The AUR package and `omarchy-install-emacs`
> both need an administrator. In user mode `install.sh` only clones the
> reference repository into `~/.local/share/yugen/omarchy-emacs` and records
> `YUGEN_ENV="omarchy"`; the theme is picked up as soon as
> `~/.config/emacs/themes/omarchy-theme.el` exists. Ask your admin for
> `yay -S omarchy-emacs` if you want the live theme/font hooks.

## Coexistence with Doom

This repo installs Doom in `~/.config/emacs`. The Omarchy integration
installs its managed files (`omarchy.el`, `themes/omarchy-theme.el`)
in the same location. The convention adopted:

- **Never touch** Doom's `init.el`.
- `doom/config.el` adds `~/.config/emacs/themes/` to
  `custom-theme-load-path` and loads the `omarchy` theme if it exists
  (`doom-theme = 'omarchy`).
- The package's `theme-set` / `font-set` hooks reload Emacs live —
  no restart needed when switching themes.

## Troubleshooting

```
omarchy-restart-emacs              # reload theme + font
systemctl --user restart emacs.service
```
