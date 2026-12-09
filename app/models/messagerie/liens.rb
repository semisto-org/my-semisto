# Les adresses de la Messagerie React (`/app/messagerie`), en un seul endroit.
#
# Décision de Michael, 2026-12-04 : les pages Chat (Campfire) et Pings de la v1
# sont retirées, la Messagerie les remplace. Tout ce qui menait à `/campfires/:id`
# ou `/pings/:id` mène ici : les anciennes adresses redirigent (cf.
# `config/routes.rb`), et les liens construits par l'application (recherche,
# activité, notifications, e-mails) l'appellent directement.
#
# L'identifiant d'un canal est celui du RECORDING du salon, celui d'un message
# direct est celui de la conversation : ceux que la Messagerie React attend.
module Messagerie::Liens
  RACINE = "/app/messagerie".freeze

  module_function

  # `message` ramène le message au milieu de la conversation (`?message=`).
  def salon(recording_ou_id, message: nil, hub: nil)
    chemin("canal", recording_ou_id, message: message, hub: hub)
  end

  def direct(conversation_ou_id, message: nil, hub: nil)
    chemin("direct", conversation_ou_id, message: message, hub: hub)
  end

  # Une ancienne adresse (`/campfires/:id`, `/pings/:id`) : on garde le hub
  # demandé et le message visé (`?autour=` de la Messagerie v1 ou `?message=`).
  # Le reste de la query (`reply_to`, `edit`, `window`) n'a plus de sens.
  def depuis_ancienne_adresse(lieu, id, query)
    message = query["message"].presence || query["autour"].presence
    message = nil unless message.to_s.match?(/\A\d+\z/)
    hub = query["hub"].presence
    hub = nil unless hub.to_s.match?(/\A\d+\z/)
    lieu == :salon ? salon(id, message: message, hub: hub) : direct(id, message: message, hub: hub)
  end

  def chemin(lieu, cible, message:, hub:)
    id = cible.respond_to?(:id) ? cible.id : cible
    query = { hub: hub, message: message }.compact.to_query
    "#{RACINE}/#{lieu}/#{id}#{"?#{query}" if query.present?}"
  end
  private_class_method :chemin
end
