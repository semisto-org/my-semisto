# Le bloc-notes personnel, « Mes notes » de la barre du bas (parité Basecamp).
#
# PLUSIEURS notes par (user, hub), rangées en onglets au-dessus de la barre
# d'outils (demande de Mohammad, 2026-11-04). Le panneau de la barre reste
# l'éditeur : on y retrouve à chaque ouverture l'onglet qu'on avait laissé.
# Avant, c'était un pad unique : chaque pad existant est devenu le premier
# onglet de son propriétaire (migration AddTabsToNotes).
#
# `pad_for` rend le PREMIER onglet (et le crée s'il n'y en a aucun) : c'est le
# chemin de l'API `/my/notes` et de l'ancien PATCH sans identifiant.
class Note < ApplicationRecord
  TITLE_MAX = 60

  belongs_to :user
  belongs_to :hub
  scope_regime :hub # ISC-204
  has_rich_text :body

  validates :title, length: { maximum: TITLE_MAX }

  scope :ordered, -> { order(:position, :id) }

  # Les onglets d'une personne dans un hub, dans l'ordre. Jamais vide.
  def self.tabs_for(user, hub)
    tabs = where(user:, hub:).ordered.to_a
    tabs.presence || [ pad_for(user, hub) ]
  end

  def self.pad_for(user, hub)
    where(user:, hub:).ordered.first || create!(user:, hub:, position: 0,
                                                 title: I18n.t("my_bar.notes_first_tab"))
  end

  # Un nouvel onglet, posé au bout de la rangée.
  def self.add_tab!(user, hub, title:)
    last = where(user:, hub:).maximum(:position)
    create!(user:, hub:, title:, position: last ? last + 1 : 0)
  end

  # Ce que l'éditeur de l'app (v2) ne sait pas garder : les cases à cocher du
  # pad v1 (Lexxy, `li role="checkbox" aria-checked`, task-lists) et les pièces
  # jointes (fichiers, images, figures). Les reprendre dans l'éditeur les
  # effacerait au premier enregistrement : une telle note se lit dans l'app et
  # se modifie dans l'ancienne version.
  V1_ONLY_MARKUP = /<(?:action-text-attachment|figure|img)\b|\baria-checked\s*=|\brole\s*=\s*["']?checkbox|\bdata-checked\b|task-list|type\s*=\s*["']?checkbox/i

  def editable_in_app?
    contenu = body&.body
    return true if contenu.nil?

    contenu.attachments.none? && !contenu.to_html.to_s.match?(V1_ONLY_MARKUP)
  end

  def display_title
    title.presence || I18n.t("my_bar.notes_untitled")
  end

  # Déplace l'onglet au rang `index` (0 = premier) et renumérote la rangée.
  def move_to!(index)
    siblings = Note.where(user_id:, hub_id:).ordered.to_a
    siblings.delete(self)
    siblings.insert(index.to_i.clamp(0, siblings.size), self)
    transaction do
      siblings.each_with_index do |note, position|
        note.update_column(:position, position) unless note.position == position
      end
    end
  end
end
