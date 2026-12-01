# ISC-205/206 — « Paramètres du hub » : namespace unique de réglages du hub
# (membres & rôles + grants d'interface, pôles, tokens API, Nova). Une seule
# implémentation ; chaque shell y pointe. Admins du hub uniquement (guard).
#
# ── LE CRITÈRE DE TRI (décision Michael, 2026-08-24 — #875) ────────────────────
#
#   Ce qui concerne UN hub vit ICI (`/hub_settings`).
#   Ce qui traverse LES hubs vit dans Adminland (`/adminland`).
#
# Le même paragraphe est écrit dans `Adminland::BaseController`, volontairement :
# on ne se demande pas « où était-ce avant ? » mais « combien de hubs cet écran
# regarde-t-il ? ». Un seul → ici. Depuis #875 ce namespace abrite donc aussi la
# corbeille du hub, ses projets, ses modèles, ses catégories de messages, les
# noms d'outils, les réassignations, les exports et les groupes — tous descendus
# d'Adminland tels quels, sans refonte.
module HubSettings
  class BaseController < ApplicationController
    before_action :require_hub
    before_action :require_admin
  end
end
