# Ce que l'éditeur riche des écrans React sait relire et renvoyer (`BALISES` de
# frontend/src/pages/messaging/rich.ts). Il garde TOUT ce que l'éditeur v1 écrit :
# le texte et ses titres (h1 à h6), exposants, filets, tableaux, surlignage, cases à
# cocher, et chaque pièce jointe, de n'importe quelle nature (fichier, image, note
# vocale, fichier devenu introuvable, contenu de l'éditeur v1 comme un filet
# horizontal, image distante). Une pièce traverse l'éditeur comme un bloc atomique
# et ressort intacte (`RichBodyWithAttachments`) : seule une pièce déjà portée par le
# corps se garde, un sgid ou un contenu étranger ne s'attache jamais.
#
# Une vidéo ou un son bruts, un cadre intégré, un bloc dépliable ou une liste de
# définitions (`REFUSEES`) ne s'éditent pas, mais ils traversent l'éditeur comme des
# blocs atomiques gardés intacts (`PreservedBlocks`) : la personne peut les retirer ou les
# déplacer, jamais les modifier, et le serveur ne reçoit jamais ces balises du client.
# Reste à la lecture seule ce que `RichBodyWithAttachments` supprimerait à l'enregistrement
# (filet `text/html`, image distante sans type d'image) et un `<img>` brut dont l'adresse
# n'est pas web ou du stockage (`SafeRichAttachments::SAFE_ADDRESS`). Une pièce ou une image
# DANS un bloc gardé n'entre pas dans ce compte : le bloc revient tel que stocké.
#
# Partagé par les descriptions, notes et corps des écrans de projet, d'Academy et du
# Playbook, la description du projet (`ProjectSettings`) et la reprise d'un brouillon
# (`MyDrafts`, `DraftResumption`).
module RichEditor
  TAGS = %w[p br div strong b em i s u del strike a blockquote pre code ul ol li h1 h2 h3 h4 h5 h6 sup sub hr
               table thead tbody tfoot tr th td mark img].freeze
  # Ce que l'éditeur dépouillerait avec son contenu, et que l'assainisseur d'ActionText
  # garde au rendu : ces blocs sont gardés intacts par `PreservedBlocks`. Toute autre balise
  # inconnue (enveloppe de thème comme `figure` ou `span`, balise que l'assainisseur
  # efface comme `script`) est déballée ou écartée sans perdre un contenu.
  REFUSED = %w[video audio source iframe object embed details summary dl dt dd].freeze
  RECORD = ActionText::Attachment.tag_name

  # `content` : un ActionText::RichText, son ActionText::Content, ou nil.
  def self.readable_back_with_attachments?(content)
    content = content.body if content.is_a?(ActionText::RichText)
    return true if content.nil?

    fragment = Nokogiri::HTML5.fragment(content.to_html)
    !RichBodyWithAttachments.lost_attachment?(fragment)
  end

  # Même règle : les pièces de toute nature passent (voir plus haut).
  def self.readable_back?(content) = readable_back_with_attachments?(content)
end
