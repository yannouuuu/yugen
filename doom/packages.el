;; packages.el -*- lexical-binding: t; -*-
;;
;; Déclarations de paquets. Les paquets fournis par les modules de
;; init.el sont installés automatiquement — ne pas les redéclarer ici.

;; Terminal propulsé par libghostty (moteur VT de Ghostty).
;; Le module natif (Zig) est téléchargé automatiquement au premier
;; lancement : M-x ghostel-download-module si besoin.
(package! ghostel)

;; Intégration evil pour ghostel (navigation hjkl, ESC, curseur).
(package! evil-ghostel)
