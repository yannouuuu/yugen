;; packages.el -*- lexical-binding: t; -*-
;;
;; Déclarations de paquets. Les paquets fournis par les modules de
;; init.el sont installés automatiquement — ne pas les redéclarer ici.

;; Terminal propulsé par libghostty (moteur VT de Ghostty).
;; Au premier lancement, Ghostel propose de télécharger le module natif
;; (ghostel-module-auto-install vaut `ask` par défaut) ; sinon :
;; M-x ghostel-download-module, ou M-x ghostel-module-compile avec Zig.
(package! ghostel)

;; Intégration evil pour ghostel (navigation hjkl, ESC, curseur).
(package! evil-ghostel)
