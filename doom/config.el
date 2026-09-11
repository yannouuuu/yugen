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
(add-to-list 'default-frame-alist '(undecorated-round . t))
(setq treemacs-width 34)

;; ── Thème ───────────────────────────────────────────────────────────
(defvar +yugen/rose-bg "#f9f2f3" "Fond rosé très pâle.")
(defvar +yugen/rose-accent "#b76e79" "Rose or — accent discret.")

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

(if (eq +yugen-env 'omarchy)
    ;; Omarchy : le thème est régénéré par `omarchy-theme-set' dans
    ;; ~/.config/emacs/themes/ (paquet AUR omarchy-emacs). On s'y branche
    ;; sans toucher à l'init.el géré par l'intégration.
    (let ((themes-dir (expand-file-name "themes" user-emacs-directory)))
      (when (file-exists-p (expand-file-name "omarchy-theme.el" themes-dir))
        (add-to-list 'custom-theme-load-path themes-dir)
        (setq doom-theme 'omarchy)))
  ;; Autonome : base claire + filtre rosé appliqué à chaque changement de thème.
  (setq doom-theme 'doom-nord-light)
  (add-hook 'enable-theme-functions #'+yugen/apply-rose-filter))

;; ── LSP : eglot (client léger) ──────────────────────────────────────
(after! eglot
  (setq eglot-autoshutdown t
        eglot-send-changes-idle-time 0.3)
  ;; PostgreSQL : serveur sqls (AUR), installé par install.sh.
  (add-to-list 'eglot-server-programs '(sql-mode . ("sqls"))))

;; ── SQL ─────────────────────────────────────────────────────────────
(after! sql
  (setq sql-postgres-login-params '((user :default "postgres")
                                    (database :default "postgres"))
        sql-postgres-program "psql"))

;; ── Org : hub de productivité ───────────────────────────────────────
;; Tout vit dans ~/org. Raccourcis Doom : SPC o a (agenda), SPC X (capture).
(setq org-directory "~/org/")

(after! org
  ;; Agenda : tous les .org du répertoire, récursivement.
  (setq org-agenda-files
        (when (file-directory-p org-directory)
          (directory-files-recursively org-directory "\\`[^.].*\\.org\\'"))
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

(defface +yugen/rose-accent-face
  '((t (:foreground "#b76e79" :weight bold)))
  "Rose or — accent discret pour les mots-clés NEXT.")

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
