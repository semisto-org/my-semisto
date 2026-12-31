# v2 : le bas de page que toute fiche hérite de la spine (v1
# `shared/boost_bar`, `shared/comment_thread`, `shared/_subscription_block`) :
# les boosts, le fil de commentaires et le bloc d'abonnés, lus pour UN lecteur.
# Écrit une fois pour la réunion et la rétrospective ; `writable` est le droit
# d'écrire au projet (un lecteur lit le fil sans y poster ni abonner personne).
module RecordingThreadFields
  HELPERS = ApplicationController.helpers

  module_function

  def call(recording, viewer:, writable:)
    {
      # Chaque commentaire porte ce que lit son ••• (v1 `shared/_comment_menu`).
      comments: commentaires(recording, viewer, writable),
      can_comment: writable,
      # Lisible par tous, posé et retiré par qui écrit au projet (`Boost` garde la frontière).
      boosts: recording.boosts.includes(:booster).map { |b| { id: b.id, content: b.content, author: b.booster&.display_name, mine: b.booster_id == viewer&.id } },
      can_boost: writable,
      subscription: subscription(recording, viewer, writable)
    }
  end

  def commentaires(recording, viewer, writable)
    list = recording.comments.includes(:creator, :recordable).to_a
    menu = CommentMenuFields.new(list, viewer: viewer, writable: writable)
    list.map { |c| commentaire(c).merge(menu.for(c)) }
  end

  # Qui sera prévenu, et les deux gestes de v1 : « Ne pas me notifier / Me
  # notifier » sur sa propre souscription, et « Ajouter/retirer des
  # personnes… » parmi qui peut voir la fiche (`mentionable_users`, la même
  # pièce fermée que l'API applique). Les candidats ne partent qu'à qui écrit
  # au projet : un lecteur n'abonne personne. Nova, l'utilisateur IA, n'est
  # jamais proposé : il ne lit aucune notification.
  #
  # Sur une réunion / événement, le cercle participants ∪ organisateurs EST
  # l'audience (`comment_audience`) : `can_manage_people` est faux (on change
  # les prévenus en changeant les participants), `can_opt_out` est faux pour
  # eux, et leurs lignes candidat portent `locked`.
  def subscription(recording, viewer, writable)
    strengths = recording.always_comment_recipients.index_by(&:id)
    force_circle = recording.recordable.respond_to?(:always_comment_recipients)
    subscribers = recording.comment_audience.sort_by { |u| [ strengths.key?(u.id) ? 0 : 1, u.display_name.to_s ] }
    project = recording.bucket
    candidates = writable && project.respond_to?(:mentionable_users) ? project.mentionable_users.par_nom.to_a.reject(&:ai?) : []
    subscriber_ids = subscribers.map(&:id).to_set
    {
      sentence: I18n.t(HELPERS.subscription_sentence_key(recording), count: subscribers.size),
      subscribers: subscribers.map { |u| { id: u.id, name: u.display_name } },
      subscribed: subscriber_ids.include?(viewer&.id),
      can_subscribe: writable,
      can_opt_out: writable && !recording.always_notified?(viewer),
      can_manage_people: writable && !force_circle,
      candidates: candidates.map { |u|
        {
          id: u.id,
          name: u.display_name,
          subscribed: subscriber_ids.include?(u.id),
          locked: strengths.key?(u.id)
        }
      }
    }
  end

  def commentaire(c)
    body = c.recordable
    {
      id: c.id,
      author: c.creator&.display_name,
      created_at: c.created_at.iso8601(3),
      created_label: I18n.l(c.created_at, format: "%-d %B %Y à %H:%M"),
      body_html: (body.body.to_s if body.respond_to?(:body) && body.body.present?),
      voice_note: body.respond_to?(:voice_note) && body.voice_note.attached?
    }
  end
end
