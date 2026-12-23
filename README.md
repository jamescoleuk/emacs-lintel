# Lintel

Lintel is a native Mac toolbar for Emacs. It puts real Mac buttons in the title bar of each frame. The lintel is the beam at the top of a window.

![A native Mac toolbar in the title bar: grouped icon buttons, and a red badge on the mail button](screenshots/toolbar.png)

The buttons use SF Symbols, the icon set from Apple. macOS draws them and their badges, so they follow the light or dark look of the window.

## Requirements

- A Mac with Apple silicon and macOS 26 or later.
- Emacs 31.1 or later, built with `--with-ns` and `--with-modules`. The `emacs-plus@31` formula for Homebrew has both.

You do not need Xcode.

## Install

With the package manager that comes with Emacs, put this in your `init.el`:

```elisp
(use-package lintel
  :vc (:url "https://github.com/jamescoleuk/emacs-lintel" :rev :newest)
  :config
  (lintel-mode 1))
```

With Elpaca, replace the `:vc` line with this one:

```elisp
  :ensure (:host github :repo "jamescoleuk/emacs-lintel")
```

Then restart Emacs.

The package has a part in Swift, which is a compiled module. A module is a file of machine code that Emacs loads into itself. The first time you show the toolbar, the package downloads the module from the GitHub release. If the SHA-256 checksum matches the one in `lintel.el`, the package loads the module. If not, it deletes the file and reports an error. To run your own build instead, see [Build the module](#build-the-module).

## Choose the buttons

Set `lintel-items` to a list of buttons, in order. Put this in the `use-package` form, before `:config`:

```elisp
  :custom
  (lintel-items
   '((find-file :label "Open" :symbol "folder" :command find-file :help "Open a file")
     (buffers :label "Buffers" :symbol "square.on.square" :command switch-to-buffer)
     space
     (agenda :label "Agenda" :symbol "calendar" :command org-agenda-list)))
```

Each button is a name of your choice, then these properties:

| Property | Meaning |
| --- | --- |
| `:label` | The text of the button. |
| `:symbol` | The name of an icon from the SF Symbols app, which is a free download from Apple. |
| `:command` | The command that a click runs. |
| `:help` | The tooltip, or a function that returns it. |
| `:tint` | A colour for the icon, as `"#RRGGBB"`. |
| `:status` | A function that returns properties to use in place of the ones here. |

The word `space` between two buttons starts a new group.

A click runs the command in the frame that you clicked. A prefix argument works too: press `C-u`, then click.

## Show a badge

A badge is the small red mark on a button. Use `:status` for a badge that changes, for example a count of unread mail:

```elisp
(defun my/mail-status ()
  "The unread count, if there is any unread mail."
  (when (> my/unread-count 0)
    (list :badge my/unread-count)))
```

Then add `:status my/mail-status` to the button. A badge is a number, a short text, or `t` for a plain dot.

The toolbar does not watch your data. When the count changes, call `lintel-refresh`.

## Change the look

Set `lintel-display` to `icon`, `label` or `both`. This is `both`:

![The same toolbar with a label under each icon](screenshots/labels.png)

To give the title bar the colour of the page, add this to your `early-init.el`:

```elisp
(add-to-list 'default-frame-alist '(ns-transparent-titlebar . t))
```

If the window is too narrow for all the buttons, macOS moves the rest into a menu.

![A narrow window with a menu for the other buttons](screenshots/narrow.png)

## The line below the title

If you use [Sash](https://github.com/jamescoleuk/emacs-sash) and the frame has a project, the title is the project. Lintel then shows the buffer in the line below.

To show something else, set `lintel-subtitle` to a function. It gets a frame and returns a text, or `nil` for no line. This shows the folder of the buffer:

```elisp
(setopt lintel-subtitle
        (lambda (frame)
          (with-current-buffer (window-buffer (frame-selected-window frame))
            (abbreviate-file-name default-directory))))
```

If you never want such a line, set `lintel-subtitle` to `nil`.

## Limits

- The toolbar does not respond while Emacs is busy, because both use the same thread.
- The package reads one private field of the Emacs window to find the window of a frame. If a later Emacs renames that field, the toolbar reports an error.
- `lintel-mode` turns `tool-bar-mode` off, because a window has room for one toolbar.

## Build the module

This part needs Xcode.

1. Change the code in `Sources/Lintel`.
2. Run `make` in the folder of the package. This writes `lintel-module.dylib`, which the package uses in place of the release.
3. Restart Emacs, because Emacs cannot unload a module.

`Sources/CEmacsModule` holds the C header from Emacs that the module needs.

## Publish a release

1. Set the new version in `lintel.el`, in the `Version` line and in `lintel--module-version`.
2. Run `make stamp`. This builds the module and writes its checksum into `lintel.el`.
3. Commit `lintel.el`.
4. Create the release from the same build, before you push the commit:

   ```bash
   gh release create v0.3.0 lintel-module.dylib --draft
   ```

5. Push the commit, then publish the draft on GitHub.

## Its fellows

Lintel is a part of [Emacs Mac Frame](https://github.com/jamescoleuk/emacs-mac-frame), a set of native Mac controls around Emacs. The others are:

- [Jamb](https://github.com/jamescoleuk/emacs-jamb): a file sidebar.
- [Sill](https://github.com/jamescoleuk/emacs-sill): a status bar in place of the mode lines.
- [Sash](https://github.com/jamescoleuk/emacs-sash): one project for each frame.

## Licence

GPL-3.0 or later. See [LICENSE](LICENSE).
