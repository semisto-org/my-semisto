# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin "@rails/actioncable", to: "actioncable.esm.js"
# #848 — app/javascript/cable_state_shim.js : rend à ActionCable un adaptateur
# WebSocket dont les constantes d'état sont énumérables (Chrome 151 ne les
# expose plus ainsi, et `Connection#getState` les énumère).
pin "cable_state_shim"
# Sentry servi par un CDN externe : `preload: false` pour qu'AUCUN modulepreload
# jsdelivr ne soit émis dans le <head>. Combiné à l'import dynamique gardé par le
# DSN dans app/javascript/sentry.js, jsdelivr est totalement hors du chemin de
# bootstrap — un CDN injoignable (anti-tracking iOS, bloqueur) ne peut plus
# empêcher Stimulus de démarrer (bug menu mobile, Michael 2026-07-11).
pin "@sentry/browser", to: "https://cdn.jsdelivr.net/npm/@sentry/browser@8/+esm", preload: false
pin "sentry" # app/javascript/sentry.js — charge Sentry en dynamique si un DSN est présent
# #800 — app/javascript/focus_composer.js : donner le focus à un champ de
# composeur, éditeur riche compris. Deux contrôleurs en dépendent (⇧C et la
# révélation d'une section) ; ils s'étaient cassés au même endroit.
pin "focus_composer"
# #1367 — app/javascript/frame_visit_guard.js : la visite Drive différée qu'une
# frame `turbo_action: "advance"` lance APRÈS son rendu commence par `stop()`, et
# avalait donc tout clic pleine page parti dans les ~130 ms précédentes. Le garde
# est posé sur `session.visit`, une seule fois, pour les 8 gabarits concernés.
pin "frame_visit_guard"
# app/javascript/preserve_scroll.js : toute action (POST, PATCH, DELETE) qui revient sur la même page garde la position
# de défilement (`data-preserve-scroll="false"` pour s'en passer).
pin "preserve_scroll"
# #1035 — app/javascript/hill_curve.js : LA courbe de la colline, côté client.
# Le composer (glisser) et le pager (lecture des instantanés) la recopiaient
# chacun, et tous deux étaient restés sur la sinusoïde d'avant #877 pendant que
# le serveur dessinait une smoothstep. Une seule formule, deux importateurs.
pin "hill_curve"
# #1169 — app/javascript/autosave_guard.js : « une sauvegarde de fond ne vide
# jamais rien » (ISA, 2026-09-09). La règle est écrite UNE fois, en dehors de
# tout contrôleur, pour que les trois autosaves de l'app (notes de point, notes
# de séance, bloc-notes de la barre du bas) puissent la partager plutôt que de
# la réécrire chacun de travers — c'est exactement comme ça qu'on a perdu des
# notes la première fois.
pin "autosave_guard"
# #751 — app/javascript/conceptio_offline.js : le magasin IndexedDB et la file
# de synchronisation du mode offline de Conceptio. `preload: false` + import
# DYNAMIQUE dans `concept_canvas_controller.js` : personne ne paie IndexedDB
# hors de l'éditeur de plan.
pin "conceptio_offline", preload: false
# #1192 — app/javascript/conceptio_preferences.js : le magasin des préférences de
# calques de l'éditeur (une seule mécanique pour WASPA, WalOnMap et croquis ;
# écritures groupées, miroir localStorage pour le terrain). Les DEUX contrôleurs
# de l'éditeur l'importent — d'où un module et non une copie dans chacun.
pin "conceptio_preferences"
# #1325 — app/javascript/background_pose.js : la chaîne de `transform` d'un fond
# de plan (décalage, rotation, échelle). Le contrôleur d'orientation et celui du
# canvas la posent tous les deux ; un `transform` recopié est un `transform` qui
# diverge (bug des tuiles restées en `slice`, 2026-09-10).
pin "background_pose"
pin_all_from "app/javascript/controllers", under: "controllers"
pin "trix"
pin "trix_fr" # app/javascript/trix_fr.js — le dictionnaire FR de la barre d'outils Trix
pin "@rails/actiontext", to: "actiontext.esm.js"
# Requis par les téléversements Lexxy : son nœud d'upload fait
# `await import("@rails/activestorage")` au premier fichier déposé. Sans ce pin,
# l'import échoue AVANT tout réseau et la pièce jointe disparaît sans un mot
# (vu au navigateur sur le pad « Mes notes », premier écran de l'app à ouvrir
# l'upload Lexxy). `preload: false` : personne ne le paie avant un upload.
pin "@rails/activestorage", to: "activestorage.esm.js", preload: false
# Lexxy — l'éditeur riche du chat (#597). Servi par Propshaft depuis le gem
# (aucun CDN : `lexxy.js` vit dans `lexxy/app/assets/javascript`). `preload:
# false` + import DYNAMIQUE dans `chat_editor_controller.js` : 612 Ko minifiés
# n'ont rien à faire dans le bootstrap de TOUTES les pages pour un éditeur qui
# ne sert que sur l'écran de chat.
pin "lexxy", to: "lexxy.min.js", preload: false
# Leaflet VENDORISÉ (vendor/javascript/leaflet.js) — carte de l'annuaire My Semisto
# (ISC-277). Import dynamique dans le contrôleur Stimulus : aucun asset runtime
# externe hormis les tuiles CARTO. CSS : app/assets/stylesheets/leaflet.css.
pin "leaflet", to: "leaflet.js"
# perfect-freehand VENDORISÉ (vendor/javascript/perfect-freehand.js, MIT, 3,7 Ko)
# — le contour à largeur variable sous la pression du stylet, ce qui fait
# qu'un trait de tablette graphique « sent » le papier (ISC-603). Import
# dynamique dans concept_canvas : personne ne le paie hors de l'éditeur.
pin "perfect-freehand", to: "perfect-freehand.js", preload: false
# PDF.js VENDORISÉ (vendor/javascript/pdfjs.js + pdfjs.worker.js, pdfjs-dist
# 4.10.38, Apache-2.0) — la liseuse des Carnets (2026-10-23) : le PDF se lit
# page par page, dessiné en canvas, sans bouton de téléchargement ni
# d'impression. Import dynamique : personne ne le paie hors de la liseuse.
pin "pdfjs", to: "pdfjs.js", preload: false

# ISC-1437 (2026-09-21) — la co-édition des notes de point : Yjs + ProseMirror
# (y-prosemirror) en UN module vendu, `vendor/javascript/collab-vendor.js`,
# construit par `bin/collab-vendor-build` (bun build depuis
# `vendor/collab-vendor/entry.js`). Pourquoi un bundle et pas 41 pins jspm :
# les fichiers de ga.jspm.io importent des « chunks » partagés (`../_/xxxx.js`)
# que `bin/importmap pin` ne télécharge pas — mesuré le 2026-09-21, 40 × 404 et
# « Failed to fetch dynamically imported module ». Un seul fichier, une seule
# instance de Yjs, rien de préchargé : `collab-note` l\x27importe en dynamique.
pin "collab-vendor", to: "collab-vendor.js", preload: false
pin_all_from "app/javascript/collab", under: "collab", preload: false
