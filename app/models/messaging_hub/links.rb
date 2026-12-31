# Les adresses de la Messagerie React (`/app/messaging`), en un seul endroit.
#
# Décision de Michael, 2026-12-04 : les pages Chat (Campfire) et Pings de la v1
# sont retirées, la Messagerie les remplace. Tout ce qui menait à `/campfires/:id`
# ou `/pings/:id` mène ici : les anciennes adresses redirigent (cf.
# `config/routes.rb`), et les liens construits par l'application (recherche,
# activité, notifications, e-mails) l'appellent directement.
#
# L'identifiant d'un canal est celui du RECORDING du salon, celui d'un message
# direct est celui de la conversation : ceux que la Messagerie React attend.
module MessagingHub::Links
  ROOT = "/app/messaging".freeze

  module_function

  # `message` ramène le message au milieu de la conversation (`?message=`).
  def room(recording_or_id, message: nil, hub: nil)
    path("channel", recording_or_id, message: message, hub: hub)
  end

  def direct(conversation_or_id, message: nil, hub: nil)
    path("direct", conversation_or_id, message: message, hub: hub)
  end

  # Une ancienne adresse (`/campfires/:id`, `/pings/:id`) : on garde le hub
  # demandé et le message visé (`?around=` de la Messagerie v1 ou `?message=`).
  # Le reste de la query (`reply_to`, `edit`, `window`) n'a plus de sens.
  def from_former_address(venue, id, query)
    message, hub = message_and_hub(query)
    venue == :salon ? room(id, message: message, hub: hub) : direct(id, message: message, hub: hub)
  end

  # L'accueil de la Messagerie, hub demandé gardé (`/messaging`).
  def accueil(hub: nil)
    query = { hub: hub }.compact.to_query
    "#{ROOT}#{"?#{query}" if query.present?}"
  end

  # Le panneau d'un fil ouvert à droite de sa conversation.
  def thread(venue, target, root, hub: nil)
    id = target.respond_to?(:id) ? target.id : target
    root_id = root.respond_to?(:id) ? root.id : root
    query = { hub: hub }.compact.to_query
    "#{ROOT}/#{venue}/#{id}/thread/#{root_id}#{"?#{query}" if query.present?}"
  end

  # The discussion of a map of Terranova, on one of its sides, or one of its threads.
  def map(map_id, side: "team", message: nil, thread: nil, hub: nil)
    query = { hub: hub, message: message }.compact.to_query
    "#{ROOT}/maps/#{map_id}#{"/client" if side == "client"}#{"/thread/#{thread}" if thread}#{"?#{query}" if query.present?}"
  end

  # La vue « Fils » de la colonne.
  def threads(hub: nil)
    react_view("threads", hub: hub)
  end

  # La vue « Gardés de côté » ; `processed: true` pour ceux qu'on a traités.
  def saved_items(processed: false, hub: nil)
    react_view("saved", hub: hub, status: (processed ? "completed" : nil))
  end

  # Une ancienne adresse de la Messagerie v1 (`/messaging/...`) : on garde le
  # hub, le message visé (`?message=` ou `?around=`) et l'état « traités » de
  # la vue des gardés (`?status=completed`) ; le reste n'a plus de sens.
  def from_messaging(query, location: nil, id: nil, thread: nil, view: nil)
    message, hub = message_and_hub(query)
    if view == :fils
      threads(hub: hub)
    elsif view == :gardes
      saved_items(processed: query["status"].to_s == "completed", hub: hub)
    elsif location.nil?
      accueil(hub: hub)
    else
      react_venue = location == :salon ? "channel" : "direct"
      return thread(react_venue, id, thread, hub: hub) if thread.to_s.match?(/\A\d+\z/)

      path(react_venue, id, message: message, hub: hub)
    end
  end

  def message_and_hub(query)
    message = query["message"].presence || (query["around"] || query["autour"]).presence
    message = nil unless message.to_s.match?(/\A\d+\z/)
    hub = query["hub"].presence
    hub = nil unless hub.to_s.match?(/\A\d+\z/)
    [ message, hub ]
  end

  def react_view(name, hub:, status: nil)
    query = { hub: hub, status: status }.compact.to_query
    "#{ROOT}/#{name}#{"?#{query}" if query.present?}"
  end
  private_class_method :react_view

  def path(venue, target, message:, hub:)
    id = target.respond_to?(:id) ? target.id : target
    query = { hub: hub, message: message }.compact.to_query
    "#{ROOT}/#{venue}/#{id}#{"?#{query}" if query.present?}"
  end
  private_class_method :path
end
