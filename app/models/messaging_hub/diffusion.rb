# v2 : le temps réel de la Messagerie en JSON, À CÔTÉ des flux Turbo de la v1.
#
# La v1 diffuse du HTML rendu (Turbo Stream) ; l'app React ne sait rien en
# faire. Plutôt que de casser la v1, chaque geste qui diffuse déjà en HTML
# diffuse aussi ici un SIGNAL, sans contenu : « tel message a changé dans telle
# conversation », « ta colonne a changé », « untel écrit ». Le client relit
# alors par l'API, avec SES droits (le menu ··· d'un message, `mien`, `editable`
# se calculent par personne : un HTML commun ne le pouvait pas, un signal le
# laisse à la requête).
#
# Les flux, et qui s'y abonne (`MessagingChannel`, qui vérifie l'accès) :
#   • `conversation(lieu, id)` : un canal (id du recording du salon) ou un
#     message direct (id de la conversation) ; ceux qui peuvent le lire ;
#   • `personnel(user, hub)` : la colonne et « … écrit » ; la personne seule.
#
# Les modèles l'appellent APRÈS leurs diffusions v1, et une panne ici (cable
# injoignable, sérialisation) est journalisée (`Rails.error.report`) sans
# remonter : elle ne doit casser ni l'écriture ni la v1. L'écran v2 garde son
# relevé de secours.
module MessagingHub::Diffusion
  module_function

  def conversation(venue, id) = "messagerie:#{venue}:#{id}"
  def personal(user, hub) = "messagerie:personne:#{user.id}:#{hub.id}"

  # `quoi` : cree, modifie (texte, réaction, aperçu, résumé de fil) ou retire.
  def message!(message, what)
    without_breaking do
      report_message(message, what)
    end
  end

  def report_message(message, what)
    venue, id =
      case message
      when CampfireLine then [ "canal", message.campfire&.recording&.id ]
      when PingMessage then [ "direct", message.ping_conversation_id ]
      end
    return if id.nil?

    ActionCable.server.broadcast(conversation(venue, id), {
      type: "message", quoi: what.to_s, id: message.id,
      racine_id: message.thread_parent_id, dans_le_flux: message.dans_le_flux?
    })
  end

  # Les non-lus de la colonne ont changé (`Notification.broadcast_count_to`).
  def colonne!(user, hub)
    return if user.nil? || hub.nil?

    without_breaking { ActionCable.server.broadcast(personal(user, hub), { type: "colonne" }) }
  end

  # A discussion of a map in Terranova moved (`MessagingHub::MapAlert`).
  def map!(user, hub, map_id)
    without_breaking { ActionCable.server.broadcast(personal(user, hub), { type: "map", id: map_id }) }
  end

  # « … écrit » : un signal que le client éteint seul après quelques secondes.
  def ecrit!(recipient, hub, lieu:, id:, auteur:)
    without_breaking do
      ActionCable.server.broadcast(personal(recipient, hub), {
        type: "ecrit", lieu: lieu, id: id.to_i, qui: { id: auteur.id, name: auteur.display_name }
      })
    end
  end

  def without_breaking
    yield
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { source: "messagerie.diffusion" })
    nil
  end
end
