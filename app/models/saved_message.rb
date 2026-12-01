# « Garder de côté » un message de la Messagerie (Michael, 2026-11-04) : « J'ai
# souvent des messages que je veux garder de côté parce qu'ils me signalent
# quelque chose à faire. Sur Slack, j'utilisais l'outil Bookmark. »
#
# Une marque PERSONNELLE posée sur une ligne de salon (`CampfireLine`) ou un
# message direct (`PingMessage`) : personne d'autre ne la voit, et elle n'écrit
# rien dans le canal. Comme le « Plus tard » de Slack, elle a deux états : à
# traiter (`completed_at` nul) et traitée. Garder de nouveau un message traité
# le remet à traiter.
#
# « Créer une tâche » en fait un rappel perso de « Mes tâches »
# (`PersonalReminder`) qui garde le lien vers le message, et range la marque
# dans les traitées : la chose à faire a changé de lieu.
#
# Ne pas confondre avec `Bookmark` (les signets de la My Bar), qui vise les
# recordings de la spine et n'a pas d'état « traité ».
class SavedMessage < ApplicationRecord
  TYPES = %w[CampfireLine PingMessage].freeze
  EXCERPT_MAX = 200

  belongs_to :user
  belongs_to :hub
  belongs_to :message, polymorphic: true
  belongs_to :personal_reminder, optional: true
  scope_regime :hub # ISC-204

  validates :message_type, inclusion: { in: TYPES }
  validates :message_id, uniqueness: { scope: %i[user_id message_type] }

  scope :for_owner, ->(user, hub) { where(user: user, hub: hub) }
  scope :open, -> { where(completed_at: nil) }
  scope :completed, -> { where.not(completed_at: nil) }

  def self.keep!(user, hub, message)
    saved = find_or_initialize_by(user: user, message_type: message.class.name, message_id: message.id)
    saved.hub ||= hub
    saved.completed_at = nil
    saved.save!
    saved
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  def completed? = completed_at.present?

  def complete! = update!(completed_at: completed_at || Time.current)

  def reopen! = update!(completed_at: nil)

  # Le texte du message, sur une ligne — le titre du rappel et l'extrait de la
  # liste. Un message sans texte (un fichier, une note vocale) se nomme par son
  # auteur.
  def excerpt
    texte = message&.body.to_s.squish
    return I18n.t("messagerie.gardes.sans_texte", auteur: message&.creator&.display_name.to_s) if texte.blank?

    texte.truncate(EXCERPT_MAX)
  end

  # « Créer une tâche » : le rappel naît dans « Mes tâches » du même hub, la
  # marque est rangée dans les traitées. Idempotent : un message déjà
  # transformé rend son rappel.
  def to_reminder!
    transaction do
      if personal_reminder.nil?
        self.personal_reminder = PersonalReminder.create!(user: user, hub: hub, title: excerpt)
      end
      self.completed_at ||= Time.current
      save!
    end
    personal_reminder
  end
end
