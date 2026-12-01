# Les fils de discussion de la Messagerie (#1444) — lignes de salon et messages
# directs.
#
# Une réponse de fil pointe la RACINE (`thread_parent`) : pas de fil dans le fil,
# répondre à une réponse rejoint le fil de sa racine. Décision de Michael
# (2026-10-05) : l'information ne doit pas se retrouver « cachée ». D'où
# `also_in_channel`, vrai par défaut — la réponse paraît AUSSI dans le flux
# principal, marquée « a répondu dans un fil » ; décochée, elle ne vit que dans
# le fil.
#
# La racine porte `thread_replies_count` (compteur Rails) et
# `last_thread_reply_at` : le « N réponses · il y a 5 min » sous le message se
# lit sans requête.
#
# Le modèle qui inclut ce module définit `conteneur_du_fil` (le salon ou la
# conversation, que racine et réponses doivent partager) et `diffuser_racine`
# (la rediffusion de la racine, pour que son compteur bouge en direct).
module FilDeDiscussion
  extend ActiveSupport::Concern

  included do
    belongs_to :thread_parent, class_name: name, optional: true, counter_cache: :thread_replies_count,
                               inverse_of: :thread_replies
    has_many :thread_replies, -> { order(:created_at, :id) }, class_name: name, foreign_key: :thread_parent_id,
                              inverse_of: :thread_parent, dependent: :nullify
    has_many :thread_reads, as: :root, dependent: :delete_all
    has_many :thread_unfollows, as: :root, dependent: :delete_all

    # Le flux principal : les messages hors fil, plus les réponses envoyées
    # « aussi dans le canal ».
    scope :dans_le_flux, -> { where(thread_parent_id: nil).or(where(also_in_channel: true)) }

    before_validation :rattacher_a_la_racine
    validate :fil_dans_le_meme_canal
    after_create_commit :signaler_a_la_racine, if: :thread_parent_id?
    after_create_commit :suivre_a_nouveau, if: :thread_parent_id?
  end

  def reponse_de_fil? = thread_parent_id.present?

  def dans_le_flux? = !reponse_de_fil? || also_in_channel?

  def racine_de_fil? = !reponse_de_fil? && thread_replies_count.positive?

  # La racine du fil auquel ce message appartient — lui-même s'il en est une.
  def racine_du_fil = thread_parent || self

  # Ceux qui suivent le fil : l'auteur de la racine et tous ceux qui y ont
  # répondu, sauf qui a choisi de ne plus le suivre (`ThreadUnfollow`). Les IA
  # en sont exclues (elles ont leur summon).
  def participants_du_fil
    racine = racine_du_fil
    ids = [ racine.creator_id, *racine.thread_replies.pluck(:creator_id) ].compact.uniq
    ids -= racine.thread_unfollows.pluck(:user_id)
    User.where(id: ids).reject(&:ai?)
  end

  def suivi_par?(user) = !ThreadUnfollow.unfollowed?(user, racine_du_fil)

  # Les dernières personnes à avoir répondu, la plus récente d'abord — les
  # avatars sous la racine, comme Slack.
  def derniers_repondants(nombre = 3)
    thread_replies.to_a.reverse.map(&:creator).compact.uniq.first(nombre)
  end

  private

  # Répondre dans un fil qu'on ne suivait plus le fait suivre de nouveau, comme
  # chez Slack : qui reprend la parole attend la réponse.
  def suivre_a_nouveau
    ThreadUnfollow.follow!(creator, thread_parent) if creator
  end

  def rattacher_a_la_racine
    self.thread_parent = thread_parent.thread_parent if thread_parent&.thread_parent
  end

  def fil_dans_le_meme_canal
    return unless thread_parent

    errors.add(:thread_parent, :invalid) unless thread_parent.conteneur_du_fil == conteneur_du_fil
  end

  def signaler_a_la_racine
    racine = thread_parent
    racine.update_columns(last_thread_reply_at: created_at)
    racine.reload.diffuser_racine
  end
end
