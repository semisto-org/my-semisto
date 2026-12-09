# Ce que l'éditeur riche des écrans React sait relire et renvoyer (`BALISES` de
# frontend/src/pages/messagerie/riche.ts). Un corps qui porte autre chose (pièce
# qui n'est pas un fichier, filet, surlignage, tableau, h5, exposant, span stylé de Lexxy)
# se modifie dans l'ancienne version : le passer par l'éditeur le dépouillerait
# en silence, et l'enregistrer écrirait le corps abîmé.
#
# Partagé par la description du projet (`ReglagesDuProjet`) et la reprise d'un
# brouillon (`MesBrouillons`, `RepriseDeBrouillon`).
module EditeurRiche
  BALISES = %w[p br div strong b em i s u del strike a blockquote pre code ul ol li h1 h2 h3 h4].freeze

  # `contenu` : un ActionText::RichText, son ActionText::Content, ou nil.
  def self.relisible?(contenu)
    contenu = contenu.body if contenu.is_a?(ActionText::RichText)
    return true if contenu.nil?
    # Un fichier joint (une pièce du stockage) traverse l'éditeur : il le garde,
    # en joint et en retire. Une pièce d'une autre nature reste en v1.
    return false unless contenu.attachments.all? { _1.attachable.is_a?(ActiveStorage::Blob) }

    Nokogiri::HTML5.fragment(contenu.to_html).css("*").all? { |n| BALISES.include?(n.name) || n.name == ActionText::Attachment.tag_name }
  end
end
