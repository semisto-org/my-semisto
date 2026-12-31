# « En ligne » (Michael, 2026-10-14) — le battement de cœur d'un onglet ouvert.
#
# `presence_controller.js` poste ici toutes les minutes tant que la page est
# VISIBLE, avec les ids des personnes dont la page montre la pastille. On note
# la présence du connecté (throttle court : User::PRESENCE_THROTTLE) et l'on
# répond lesquelles de ces personnes sont en ligne — limité aux membres du hub
# courant : un id forgé d'un autre hub n'apprend rien.
class OnlinePresencesController < ApplicationController
  before_action :require_hub
  # Le battement écrit lui-même, avec son throttle : inutile de passer aussi
  # par celui des requêtes.
  skip_before_action :record_user_presence

  def create
    Current.user.record_seen!(throttle: User::PRESENCE_THROTTLE)
    ids = Array(params[:ids]).map(&:to_i).uniq.first(200)
    online = ids.empty? ? [] : current_hub.users.en_ligne.where(id: ids).pluck(:id)
    render json: { en_ligne: online }
  end
end
