# #786 — le scan de @mentions du CORPS d'un recordable de spine (message, carte,
# document, note de to-do). Extrait de `Todo#sync_note_mentions` (ISC-611), qui
# était jusqu'ici le seul endroit où citer quelqu'un dans un corps produisait
# quelque chose : ailleurs, « @Marie » était un texte mort — ni `Mention`, ni
# notification, ni ligne dans /mentions.
#
# Le scan vit au MODÈLE et non au contrôleur : c'est ce qui le rend vrai pour
# le web ET pour l'API `/api/v1/recordings`, qui écrit les mêmes recordables
# sans passer par une seule de nos vues.
#
# L'includeur fournit un `recording` (la spine porte les `Mention`, jamais le
# recordable) et déclare quel champ riche porte le texte cité :
#
#   include BodyMentions
#   mentions_in :content
#
# Le champ par défaut est `body`.
module BodyMentions
  extend ActiveSupport::Concern

  included do
    # `after_save_commit` et non `after_save` : le diff doit relire le champ
    # APRÈS l'autosave d'ActionText, sinon il scanne le corps précédent.
    after_save_commit :sync_body_mentions

    class_attribute :mention_body_field, instance_writer: false, default: :body
  end

  class_methods do
    def mentions_in(field) = self.mention_body_field = field.to_sym
  end

  private

  # Recalcul complet à chaque sauvegarde : le corps est la source de vérité, et
  # une édition doit pouvoir RETIRER une citation aussi bien qu'en ajouter une.
  #
  # Le mentionneur est `Current.user` — en son absence (import, job, seed),
  # silence complet : une reprise de masse ne doit jamais arroser quarante
  # boîtes. Seul le DELTA est notifié, donc une personne déjà citée ne reçoit
  # rien à la re-sauvegarde, et on ne se cite pas soi-même.
  def sync_body_mentions
    rec = recording
    return unless rec && Current.user

    text = public_send(mention_body_field)&.to_plain_text.to_s
    wanted =
      if text.include?("@")
        MentionParser.new(hub: rec.bucket.hub, text: text, audience: rec.bucket.mentionable_users).users.map(&:id)
      else
        []
      end
    current = rec.mentions.pluck(:mentioned_user_id)

    rec.mentions.where(mentioned_user_id: current - wanted).destroy_all
    fresh = User.where(id: wanted - current - [ Current.user.id ]).to_a
    fresh.each do |user|
      Mention.create!(mentionable: rec, mentioned_user: user, mentioner: Current.user)
      # Citer, c'est embarquer : sans l'abonnement, la personne prévenue
      # ressortirait du fil au premier commentaire.
      rec.subscribe!(user)
    end
    rec.notify!(kind: "mention", actor: Current.user, recipients: fresh) if fresh.any?
  end
end
