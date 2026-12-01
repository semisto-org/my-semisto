module Adminland
  # ── LE CRITÈRE DE TRI (décision Michael, 2026-08-24 — #875) ──────────────────
  #
  #   Ce qui concerne UN hub vit dans `HubSettings` (`/hub_settings`).
  #   Ce qui traverse LES hubs vit ici, dans Adminland (`/adminland`).
  #
  # Cette phrase est le critère, et elle est écrite ici pour que le prochain
  # écran d'administration se range tout seul, sans qu'on rouvre le débat. Avant
  # #875, la frontière était ailleurs : Adminland était déjà scopée au hub (son
  # titre disait « Adminland — Semisto Wallonie ») et abritait onze écrans
  # mono-hub, pendant que la conso Nova, qui a vocation à s'agréger sur tous les
  # hubs, vivait du côté hub. Le partage est maintenant celui de la
  # responsabilité, pas de l'habitude.
  #
  # Ce qui RESTE ici, et pourquoi :
  #   • `nova_usage`     — la dépense du réseau ; l'agrégation cross-hubs viendra.
  #   • `people_merges`  — un `User` est GLOBAL : une fusion peut porter sur deux
  #                        comptes de hubs différents (#549 : « admin du hub si
  #                        les deux comptes sont mono-hub, sinon superadmin »).
  #   • `dashboard`      — l'accueil de ce qui précède.
  #
  # ── SUR LES DROITS ───────────────────────────────────────────────────────────
  # Il n'existe PAS encore de rôle superadmin multi-hubs dans ce dépôt, et #875
  # ne l'invente pas. La garde reste EXACTEMENT celle d'avant — admin du hub
  # courant — pour que le déménagement n'affaiblisse rien en chemin. Le cadre de
  # droit multi-hubs fera l'objet d'une décision séparée.
  class BaseController < ApplicationController
    before_action :require_hub
    before_action :require_admin
  end
end
