# « Mes tâches » — le RAPPEL PERSONNEL. Michael, 2026-10-27 : « ce serait encore
# plus pratique de pouvoir y créer une tâche rapidement […] ou qu'on veut juste
# comme reminder ».
#
# Pourquoi pas une to-do : une to-do vit dans une liste, donc dans un projet, et
# tout le monde du projet la lit. Un rappel n'a ni projet ni lecteur — c'est le
# post-it qu'on se colle à soi, comme le bloc-notes de la barre du bas (`Note`),
# qui est lui aussi une annexe personnelle hors spine, bornée (user, hub).
#
# Il se lit uniquement dans « Mes tâches », à côté du travail assigné : une
# ligne à cocher, avec une date facultative, en rouge une fois dépassée.
class PersonalReminder < ApplicationRecord
  TITLE_MAX = 500

  belongs_to :user
  belongs_to :hub
  # 2026-11-04 — le rappel né d'un message « gardé de côté » : la ligne de
  # « Mes tâches » ramène au message.
  has_one :saved_message, dependent: :nullify
  # 2026-12-16 (Weekly Academy) — les détails du rappel : du texte riche et des
  # fichiers, comme les notes d'une tâche. Ils suivent le rappel quand on le
  # range dans un projet (`TaskMove#file_reminder!`).
  has_rich_text :notes
  scope_regime :hub # ISC-204

  validates :title, presence: true, length: { maximum: TITLE_MAX }
  normalizes :title, with: ->(t) { t.to_s.squish }

  scope :for_owner, ->(user, hub) { where(user: user, hub: hub) }
  scope :open, -> { where(completed_at: nil) }
  scope :completed, -> { where.not(completed_at: nil) }
  # Les datés d'abord, le plus proche en tête ; les autres ensuite, du plus
  # ancien au plus récent — l'ordre d'une liste qu'on remplit au fil de l'eau.
  scope :ordered, -> { order(Arel.sql("due_on IS NULL, due_on, created_at, id")) }

  def completed? = completed_at.present?

  def notes? = notes.present? && notes.body.present?

  # Le début des détails en texte brut, pour le post-it de « Mes tâches ».
  def notes_excerpt(limit = 160)
    return nil unless notes?

    notes.to_plain_text.squish.truncate(limit, separator: " ", omission: "…").presence
  end

  def toggle!
    update!(completed_at: completed? ? nil : Time.current)
  end
end
