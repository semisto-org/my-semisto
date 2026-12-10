# T10 Réunions (ISC-834, #997) — LA PAGE DU TYPE.
#
# Toutes les éditions d'une réunion récurrente, et le registre des décisions
# prises au fil du temps. On y arrive depuis la ligne « Type » d'une fiche
# d'événement (« voir les précédents », mockup Main).
#
# Deux gardes, et pas une de plus : le type appartient au HUB COURANT (un id
# d'un autre hub est un 404, l'isolation ne se négocie pas), et les éditions
# listées sont celles que CE lecteur peut voir (garde au modèle,
# `MeetingType#editions_visible_to`). Aucune garde d'écriture : rien ne s'écrit
# ici.
class MeetingTypesController < ApplicationController
  before_action :require_hub

  def show
    @type = current_hub.meeting_types.find(params[:id])
    # La page du type est en React (`/app/meetings/types/:id`) ; le type est celui du hub courant.
    return if redirige_vers_react(id: @type.id)

    @ledger = MeetingTypeLedger.for(type: @type, viewer: Current.user)
  end
end
