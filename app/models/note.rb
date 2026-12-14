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
  include PiecesRichesSures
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
  # note n'est modifiable dans l'app que si CHAQUE élément est dans la liste, sans
  # attribut autre que ceux
  # que l'éditeur garde : `href` sûr d'un lien, `colspan`/`rowspan` d'une
  # cellule, `style` de couleur d'un surlignage, `role`/`aria-checked` d'une
  # case à cocher. Les pièces jointes, de toute nature, traversent l'éditeur
  # (`CorpsRicheAvecPieces`). Le reste (langage d'un bloc de code, alignement,
  # tableau dimensionné…) se lit dans l'app et reste tel quel.
  EDITOR_TAGS = %w[p br div strong b em i s u del strike a blockquote pre code ul ol li h1 h2 h3 h4 h5 h6 sup sub hr
                   table thead tbody tfoot tr th td mark figure span].to_set.freeze
  SAFE_HREF = /\A\s*(https?:|mailto:)/i
  # Un style de surlignage : couleur du texte et du fond, valeurs sans piège.
  SAFE_STYLE = CorpsRicheAvecPieces::STYLE_SUR
  # L'ancien éditeur (Lexxy) enregistre ses classes de thème dans le HTML
  # (`<strong class="lexxy-content__bold">`). Celles-ci ne font que répéter la
  # balise : l'éditeur de l'app les retire sans rien perdre. Le surlignage
  # (`lexxy-content__highlight`, sur un `mark`) porte sa couleur en `style`.
  LEXXY_VISUAL_CLASSES = %w[
    lexxy-content__bold lexxy-content__italic lexxy-content__strikethrough
    lexxy-content__underline lexxy-nested-listitem
  ].to_set.freeze
  TABLE_TAGS = %w[table thead tbody tfoot tr th td].to_set.freeze
  # Ce que Lexxy écrit autour d'un tableau (`<figure class="lexxy-content__table-wrapper">`)
  # et dans un surlignage (`<mark><span class="lexxy-content__highlight">`) : de
  # simples enveloppes de thème, que l'éditeur de l'app déballe sans rien perdre.
  LEXXY_TABLE_WRAPPER = "lexxy-content__table-wrapper".freeze
  LEXXY_HIGHLIGHT = "lexxy-content__highlight".freeze

  def editable_in_app?
    contenu = body&.body
    return true if contenu.nil?

    fragment = Nokogiri::HTML5.fragment(contenu.to_html.to_s)
    return false if CorpsRicheAvecPieces.piece_perdue?(fragment)

    # Un bloc gardé intact (`BlocsGardes` : vidéo, cadre intégré…) et ce qu'il contient
    # reviennent tels que stockés : l'éditeur n'y touche pas.
    fragment.css("*").reject { _1.name == ActionText::Attachment.tag_name || EditeurRiche::REFUSEES.include?(_1.name) || BlocsGardes.dans_un_bloc?(_1) }
            .all? { |element| editor_keeps?(element) }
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
    names -= [ "class" ] if visual_class_only?(element)
    case element.name
    when "a" then names == [ "href" ] && element["href"].match?(SAFE_HREF)
    when "ul" then names.empty? || (names == [ "__lexicallisttype" ] && element["__lexicallisttype"] == "check")
    when "li" then checkbox?(element, names)
    when "mark" then mark_keeps?(element, names)
    when "figure" then names == [ "class" ] && element["class"].to_s.split == [ LEXXY_TABLE_WRAPPER ] && element.at_css("table").present?
    when "span" then names == [ "class" ] && element["class"].to_s.split == [ LEXXY_HIGHLIGHT ] && element.parent&.name == "mark"
    when "td", "th" then (names - %w[colspan rowspan]).empty? && %w[colspan rowspan].all? { element[_1].nil? || element[_1].match?(/\A\d{1,3}\z/) }
    else names.empty?
    end
  end

  # `li role="checkbox" aria-checked="true|false"` : une case à cocher, telle que
  # Lexical la sérialise (`tabindex="-1"` en plus, dans un `ul __lexicallisttype="check"`).
  def checkbox?(element, names)
    # Lexxy numérote chaque ligne (`value="n"`) : l'éditeur de l'app la renumérote, sans perte.
    names -= [ "value" ] if element["value"].to_s.match?(/\A\d{1,4}\z/)
    return true if names.empty?

    names -= [ "tabindex" ] if element["tabindex"] == "-1"
    names.sort == %w[aria-checked role] && element["role"] == "checkbox" && %w[true false].include?(element["aria-checked"])
  end

  def mark_keeps?(element, names)
    return false unless (names - %w[style class]).empty?
    return false if names.include?("class") && element["class"].to_s.split != [ "lexxy-content__highlight" ]

    !names.include?("style") || element["style"].to_s.match?(SAFE_STYLE)
  end

  def visual_class_only?(element)
    tokens = element["class"].to_s.split
    return false if tokens.empty?
    return true if tokens.all? { |token| LEXXY_VISUAL_CLASSES.include?(token) }

    # Un tableau de Lexxy : ses classes de thème ne font que dessiner la grille.
    TABLE_TAGS.include?(element.name) && tokens.all? { |token| token.start_with?("lexxy-") }
  end
end
