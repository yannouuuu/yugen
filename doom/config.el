;;; config.el -*- lexical-binding: t; -*-
;;
;; yugen (幽玄) — personnalisation.
;; Le thème est choisi selon l'environnement détecté par install.sh
;; (fichier .yugen-env écrit à côté de ce fichier) :
;;   - omarchy    : délégation à l'écosystème omarchy-emacs
;;   - standalone : thème fixe avec un filtre rosé subtil

(setq user-full-name "Yann")

;; ── Environnement (écrit par install.sh) ────────────────────────────
(defvar +yugen-env 'standalone
  "Mode d'installation : `omarchy' ou `standalone'.")
(let ((env-file (expand-file-name ".yugen-env" (dir!))))
  (when (file-exists-p env-file)
    (with-temp-buffer
      (insert-file-contents env-file)
      (goto-char (point-min))
      (when (re-search-forward "^YUGEN_ENV=\"\\([^\"]+\\)\"" nil t)
        (setq +yugen-env
              (if (equal (match-string 1) "omarchy") 'omarchy 'standalone))))))

;; ── Binaires utilisateur (~/.local) ─────────────────────────────────
;; En mode d'installation « utilisateur » (sans sudo), les serveurs LSP
;; et les outils vivent dans ~/.local/bin et ~/.local/share/npm/bin.
;; On les expose à exec-path pour qu'eglot les trouve même si le shell
;; n'a pas encore rechargé son PATH.
(defun +yugen/add-exec-path (dir)
  "Ajoute DIR à `exec-path' et à PATH s'il existe et n'y figure pas."
  (when (file-directory-p dir)
    (add-to-list 'exec-path dir)
    (let ((path (or (getenv "PATH") "")))
      (unless (member dir (split-string path ":" t))
        (setenv "PATH" (concat dir ":" path))))))

(dolist (dir (list (expand-file-name "~/.local/bin")
                   (expand-file-name "~/.local/share/npm/bin")))
  (+yugen/add-exec-path dir))

;; ── Typographie ─────────────────────────────────────────────────────
(setq doom-font (font-spec :family "JetBrainsMono Nerd Font" :size 14 :weight 'medium)
      doom-big-font (font-spec :family "JetBrainsMono Nerd Font" :size 22)
      doom-variable-pitch-font (font-spec :family "JetBrainsMono Nerd Font" :size 15)
      ;; Respiration verticale légère, sans casser les glyphes de box-drawing.
      line-spacing 0.1)

;; ── Padding : fenêtre aérée, bordures douces ────────────────────────
(add-to-list 'default-frame-alist '(internal-border-width . 14))
(add-to-list 'default-frame-alist
             (if (eq system-type 'darwin)
                 '(undecorated-round . t)
               '(undecorated . t)))
(setq treemacs-width 34)

;; ── Thème ───────────────────────────────────────────────────────────
(defvar +yugen/rose-bg "#f9f2f3" "Fond rosé très pâle.")
(defvar +yugen/rose-accent "#b76e79" "Rose or — accent discret.")

(require 'cl-lib)

(defface +yugen/rose-accent-face
  '((t (:foreground "#b76e79" :weight bold)))
  "Rose or — accent discret pour les mots-clés NEXT.")

(defun +yugen/apply-rose-filter (&rest _)
  "Applique un filtre rosé minimaliste par-dessus le thème de base.
Volontairement limité à quelques faces : un voile, pas un déguisement."
  (custom-theme-set-faces
   'user
   `(default ((t (:background ,+yugen/rose-bg))))
   `(fringe ((t (:background ,+yugen/rose-bg))))
   `(mode-line-inactive ((t (:background ,+yugen/rose-bg))))
   `(mode-line ((t (:background "#f2e6e8"))))
   `(hl-line ((t (:background "#f3e7e9"))))))

;; Dans Doom Emacs, `user-emacs-directory' est redirigé vers .local/cache/.
;; Le vrai dossier ~/.config/emacs/ (où omarchy-emacs dépose omarchy.el et
;; themes/omarchy-theme.el) est `doom-emacs-dir'.
(defvar +yugen/emacs-dir
  (or (bound-and-true-p doom-emacs-dir) user-emacs-directory)
  "Racine de la configuration Emacs (~/.config/emacs/).")

(defun +yugen/omarchy-theme-dir ()
  "Retourne le dossier du thème Omarchy courant, ou nil."
  (let ((dirs (list (expand-file-name "~/.local/state/omarchy/current/theme")
                    (expand-file-name "~/.config/omarchy/current/theme"))))
    (cl-find-if #'file-directory-p dirs)))

(defun +yugen/omarchy-shim ()
  "Retourne le fichier omarchy.el à charger, ou nil."
  (let ((candidates (list (expand-file-name "omarchy.el" +yugen/emacs-dir)
                          "/usr/share/omarchy-emacs/config/omarchy.el")))
    (cl-find-if #'file-exists-p candidates)))

(defvar +yugen/omarchy-theme-directory (+yugen/omarchy-theme-dir)
  "Dossier du thème Omarchy courant, s'il existe.")

(defvar +yugen/omarchy-shim-file (+yugen/omarchy-shim)
  "Shim omarchy.el, s'il existe.")

(defun +yugen/restore-omarchy-padding (&rest _)
  "Maintient le padding yugen (14px) après les rechargements d'omarchy.el."
  (dolist (frame (frame-list))
    (when (display-graphic-p frame)
      (set-frame-parameter frame 'internal-border-width 14)))
  (setq default-frame-alist
        (cons '(internal-border-width . 14)
              (assq-delete-all 'internal-border-width default-frame-alist))))

(defun +yugen/setup-omarchy (&rest _)
  "Charge le shim Omarchy (thème, police et watchers) puis restaure le padding."
  (when (and +yugen/omarchy-shim-file (file-exists-p +yugen/omarchy-shim-file))
    (load +yugen/omarchy-shim-file nil t))
  (when (fboundp 'omarchy-apply-theme)
    (advice-add 'omarchy-apply-theme :after #'+yugen/restore-omarchy-padding))
  (+yugen/restore-omarchy-padding))

(defun +yugen/setup-omarchy-frame (&rest _)
  "Réapplique police et padding Omarchy sur une nouvelle fenêtre emacsclient."
  (when (fboundp 'omarchy-apply-font)
    (omarchy-apply-font))
  (+yugen/restore-omarchy-padding))

(defvar +yugen/omarchy-theme-p
  (and (eq +yugen-env 'omarchy)
       +yugen/omarchy-theme-directory
       (file-exists-p (expand-file-name "omarchy-colors.el"
                                        +yugen/omarchy-theme-directory))
       (file-exists-p (expand-file-name "themes/omarchy-theme.el"
                                        +yugen/emacs-dir)))
  "Non-nil si le thème Omarchy peut être utilisé.")

(if +yugen/omarchy-theme-p
    (progn
      ;; omarchy-theme.el fait (require 'omarchy-colors) : le dossier du
      ;; thème courant doit être dans load-path avant le chargement Doom.
      (add-to-list 'load-path +yugen/omarchy-theme-directory)
      (add-to-list 'custom-theme-load-path
                   (expand-file-name "themes" +yugen/emacs-dir))
      (setq doom-theme 'omarchy)
      ;; Le shim installe les watches thème/police. On le charge après l'init
      ;; de Doom pour que la police Omarchy ne soit pas écrasée par doom-font.
      (when (and +yugen/omarchy-shim-file (not noninteractive))
        (add-hook 'doom-after-init-hook #'+yugen/setup-omarchy)
        ;; En mode daemon (emacs.service), Doom réapplique doom-font à la
        ;; création de la première fenêtre emacsclient (profondeur -100).
        (add-hook 'server-after-make-frame-hook #'+yugen/setup-omarchy-frame 90)))
  ;; Autonome : base claire + filtre rosé appliqué à chaque changement de thème.
  (setq doom-theme 'doom-nord-light)
  (add-hook 'enable-theme-functions #'+yugen/apply-rose-filter))

;; ── LSP : eglot (client léger) ──────────────────────────────────────
(after! eglot
  (setq eglot-autoshutdown t
        eglot-send-changes-idle-time 0.3)
  ;; PostgreSQL : serveur sqls (AUR ou go install), installé par install.sh.
  (add-to-list 'eglot-server-programs '(sql-mode . ("sqls")))
  (when (executable-find "sqls")
    (add-hook 'sql-mode-hook #'eglot-ensure))
  ;; Doom ne branche pas eglot pour Java avec (+lsp) et (:tools lsp +eglot).
  (when (or (executable-find "jdtls")
            (executable-find "java-language-server"))
    (add-hook 'java-mode-local-vars-hook #'eglot-ensure 'append)
    (add-hook 'java-ts-mode-local-vars-hook #'eglot-ensure 'append)))

;; ── SQL ─────────────────────────────────────────────────────────────
(after! sql
  (setq sql-postgres-login-params '((user :default "postgres")
                                    (database :default "postgres"))
        sql-postgres-program "psql"))

;; ── Org : hub de productivité ───────────────────────────────────────
;; Tout vit dans ~/org. Raccourcis Doom : SPC o a (agenda), SPC X (capture).
(setq org-directory "~/org/")
(unless (file-directory-p org-directory)
  (make-directory org-directory t))

(after! org
  ;; Agenda : le dossier entier est scanné, y compris les fichiers créés
  ;; après le démarrage (Org développe les dossiers de `org-agenda-files').
  (setq org-agenda-files (list org-directory)
        org-log-done 'time
        org-tags-column -80
        org-agenda-tags-column -80
        ;; Mots-clés : flux simple TODO → NEXT → DONE, avec états d'attente.
        org-todo-keywords
        '((sequence "TODO(t)" "NEXT(n)" "WAIT(w@/!)" "|" "DONE(d!)" "CANCEL(c@)"))
        org-todo-keyword-faces
        '(("NEXT" . +yugen/rose-accent-face)
          ("WAIT" . warning)
          ("CANCEL" . shadow)))

  ;; Captures : une entrée rapide dans l'inbox, une note.
  (setq +org-capture-todo-file "inbox.org"
        +org-capture-notes-file "notes.org"
        org-capture-templates
        '(("t" "Todo" entry
           (file+headline +org-capture-todo-file "Inbox")
           "* TODO %?\n%U\n%i" :prepend t)
          ("n" "Note" entry
           (file+headline +org-capture-notes-file "Notes")
           "* %?\n%U\n%i"))))

;; ── Terminal : ghostel ──────────────────────────────────────────────
(use-package! ghostel
  :commands (ghostel ghostel-project)
  :init
  (map! :leader
        :desc "Terminal (ghostel)" "o t" #'ghostel)
  :config
  (setq ghostel-readonly-default-mode 'copy
        ghostel-kill-buffer-on-exit t))

(use-package! evil-ghostel
  :hook (ghostel-mode . evil-ghostel-mode))
