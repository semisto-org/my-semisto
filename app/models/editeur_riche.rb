# Ce que l'éditeur riche des écrans React sait relire et renvoyer (`BALISES` de
# frontend/src/pages/messagerie/riche.ts). Il garde TOUT ce que l'éditeur v1 écrit :
# le texte et ses titres (h1 à h6), exposants, filets, tableaux, surlignage, cases à
# cocher, et chaque pièce jointe, de n'importe quelle nature (fichier, image, note
# vocale, fichier devenu introuvable, contenu de l'éditeur v1 comme un filet
# horizontal, image distante). Une pièce traverse l'éditeur comme un bloc atomique
# et ressort intacte (`CorpsRicheAvecPieces`) : seule une pièce déjà portée par le
# corps se garde, un sgid ou un contenu étranger ne s'attache jamais.
#
# Reste à la lecture seule ce que l'éditeur dépouillerait avec son contenu : une
# vidéo ou un son bruts, un cadre intégré, un formulaire (`details`, `dl`…). Le
# passer par l'éditeur le perdrait en silence, et l'enregistrer écrirait le corps abîmé.
#
# Partagé par les descriptions, notes et corps des écrans de projet, d'Academy et du
# Playbook, la description du projet (`ReglagesDuProjet`) et la reprise d'un brouillon
# (`MesBrouillons`, `RepriseDeBrouillon`).
module EditeurRiche
  BALISES = %w[p br div strong b em i s u del strike a blockquote pre code ul ol li h1 h2 h3 h4 h5 h6 sup sub hr
               table thead tbody tfoot tr th td mark img].freeze
  # Des enveloppes de thème de l'éditeur v1 (tableau dans une `figure`, surlignage dans
  # un `span`) : l'éditeur les déballe, leur contenu reste.
  ENVELOPPES = %w[figure figcaption span].freeze
  PIECE = ActionText::Attachment.tag_name

  # `contenu` : un ActionText::RichText, son ActionText::Content, ou nil.
  def self.relisible_avec_pieces?(contenu)
    contenu = contenu.body if contenu.is_a?(ActionText::RichText)
    return true if contenu.nil?

    admises = BALISES + ENVELOPPES + [ PIECE ]
    Nokogiri::HTML5.fragment(contenu.to_html).css("*").all? { |n| admises.include?(n.name) }
  end

  # Même règle : les pièces de toute nature passent (voir plus haut).
  def self.relisible?(contenu) = relisible_avec_pieces?(contenu)
end
