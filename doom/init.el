;;; init.el -*- lexical-binding: t; -*-
;;
;; yugen (幽玄) — configuration Doom Emacs
;; La stack technique se veut minimaliste : eglot plutôt que lsp-mode,
;; ghostel plutôt que vterm. Chaque module présent est utilisé.

(doom! :completion
       (vertico +icons)

       :ui
       doom                          ; la face de Doom Emacs
       dashboard                     ; écran d'accueil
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
       tree-sitter                  ; grammaires pour les modes -ts

       :lang
       (cc +tree-sitter +lsp)       ; C / C++
       (java +lsp)                  ; Java (jdtls via eglot)
       (javascript +tree-sitter +lsp) ; JS + TS
       (org +pretty +attachments)   ; agenda, captures, notes
       (python +lsp)
       rest                         ; client API REST (restclient)
       sh

       :config
       (default +bindings +smartparens))
