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

  # L'éditeur de l'app (v2) assainit ce qu'il reçoit (`assainir`, liste blanche
  # de frontend/src/pages/messagerie/riche.ts) : tout ce qui sort de cette liste
  # serait perdu au premier enregistrement. Ce test en est le miroir exact. La
  # note n'est modifiable dans l'app que si CHAQUE élément est dans la liste et
  # ne porte aucun attribut (sauf un `href` sûr sur un lien). Le reste (cases à
  # cocher, pièces jointes, tableaux, surlignage, langage d'un bloc de code,
  # h5/h6, exposants…) se lit dans l'app et se modifie dans l'ancienne version.
  EDITOR_TAGS = %w[p br div strong b em i s u del strike a blockquote pre code ul ol li h1 h2 h3 h4].to_set.freeze
  SAFE_HREF = /\A\s*(https?:|mailto:)/i
  # L'ancien éditeur (Lexxy) enregistre ses classes de thème dans le HTML
  # (`<strong class="lexxy-content__bold">`). Celles-ci ne font que répéter la
  # balise : l'éditeur de l'app les retire sans rien perdre. Le surlignage
  # (`lexxy-content__highlight`) et toute autre classe gardent la note en
  # lecture seule.
  LEXXY_VISUAL_CLASSES = %w[
    lexxy-content__bold lexxy-content__italic lexxy-content__strikethrough
    lexxy-content__underline lexxy-nested-listitem
  ].to_set.freeze

  def editable_in_app?
    contenu = body&.body
    return true if contenu.nil?
    return false if contenu.attachments.any?

    Nokogiri::HTML5.fragment(contenu.to_html.to_s).css("*").all? { |element| editor_keeps?(element) }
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

  private

  def editor_keeps?(element)
    return false unless EDITOR_TAGS.include?(element.name)

    names = element.attribute_nodes.map(&:name)
    names -= [ "class" ] if lexxy_visual_class_only?(element)
    return names.empty? unless element.name == "a"

    names == [ "href" ] && element["href"].match?(SAFE_HREF)
  end

  def lexxy_visual_class_only?(element)
    tokens = element["class"].to_s.split
    tokens.any? && tokens.all? { |token| LEXXY_VISUAL_CLASSES.include?(token) }
  end
end
