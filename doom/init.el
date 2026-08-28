;;; init.el -*- lexical-binding: t; -*-
;;
;; yugen (幽玄) — configuration Doom Emacs
;; La stack technique se veut minimaliste : eglot plutôt que lsp-mode,
;; ghostel plutôt que vterm. Chaque module présent est utilisé.

(doom! :completion
       (vertico +icons)

       :ui
       doom                          ; la face de Doom Emacs
       doom-dashboard                ; écran d'accueil
       doom-quit                     ; message de sortie
       hl-todo                       ; TODO/FIXME surlignés
       ligatures                     ; belle typographie (->, =>, …)
       ophints
       (popup +defaults)
       smooth-scrolling
       treemacs                      ; explorateur de fichiers
       vc-gutter                     ; git dans la marge
       vi-tilde-fringe
       workspaces

       :editor
       (evil +everywhere)
       file-templates
       fold
       (format +onsave)
       multiple-cursors
       snippets

       :emacs
       (dired +icons)
       electric
       (ibuffer +icons)
       undo
       vc

       :checkers
       syntax

       :tools
       editorconfig
       (eval +overlay)
       (lookup +docsets)
       (lsp +eglot)                 ; client LSP léger
       (magit +forge)               ; git + issues/PRs GitHub

       :lang
       (cc +tree-sitter)            ; C / C++
       java                         ; Java standard (jdtls via eglot)
       (javascript +tree-sitter)    ; JS + TS
       (org +pretty +attachments)   ; agenda, captures, notes
       python
       rest                         ; client API REST (restclient)
       sh

       :config
       (default +bindings +smartparens))
