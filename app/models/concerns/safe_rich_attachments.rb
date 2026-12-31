# Les pièces d'un corps riche de la Messagerie (CampfireLine, PingMessage) et des
# messages et documents de projet (Message, Document), des cartes (Card) et des liens
# cloud (CloudLink),
# triées à l'ÉCRITURE, quelle que soit la porte : écran v1, API v1, API v2.
#
# Une balise `<action-text-attachment>` sans sgid devient, au rendu, une
# « image distante » dont ActionText passe l'`url` à `image_tag`. Une adresse
# qui n'est ni web ni un fichier du stockage (`javascript:…`, un nom nu) part
# alors chercher un asset qui n'existe pas, et le rendu lève : une seule ligne
# rendait tout le salon illisible, pour tout le monde (relecture sécurité de #24).
#
# On garde ce que l'éditeur v1 produit vraiment : une pièce dont le sgid se
# résout, une image d'adresse web ou du stockage, et les pièces de contenu
# HTML de Lexxy (filet horizontal), qu'ActionText assainit au rendu, pourvu
# qu'elles ne portent pas elles-mêmes une pièce (`text/html` ou
# `application/vnd.actiontext.…`). Le reste part, sans bruit :
# il n'a jamais pu s'afficher.
module SafeRichAttachments
  extend ActiveSupport::Concern

  SAFE_ADDRESS = %r{\A(?:https?://|/rails/active_storage/)}i

  included do
    before_validation :dismiss_doubtful_attachments, prepend: true
  end

  def self.safe_attachment?(node)
    sgid = node["sgid"].to_s
    return true if sgid.present? && GlobalID::Locator.locate_signed(sgid, for: ActionText::Attachable::LOCATOR_NAME)

    url = node["url"].to_s.strip
    return url.match?(SAFE_ADDRESS) if url.present?

    # Une pièce de contenu ne doit pas en cacher une autre : son `content` est
    # rendu à son tour, et une pièce piégée imbriquée échapperait au tri.
    content = node["content"].to_s
    type = node["content-type"].to_s
    (type.include?("html") || type.match?(RichBodyWithAttachments::CONTENT_TYPE)) && content.present? && !content.match?(/action-text-attachment/i)
  rescue StandardError
    false
  end

  private

  def dismiss_doubtful_attachments
    # `has_rich_text :rich_body` (messagerie), `:body` (messages et documents de
    # projet), `:content` (cartes) ou `:notes` (liens cloud).
    name = %i[rich_text_rich_body rich_text_body rich_text_content rich_text_notes].find { self.class.reflect_on_association(_1) }
    rich = name && association(name).target
    return unless rich.is_a?(ActionText::RichText) && rich.will_save_change_to_body?

    html = rich.body.to_html
    return unless html.include?("action-text-attachment")

    fragment = Nokogiri::HTML5.fragment(html)
    doubtful = fragment.css("action-text-attachment").reject { SafeRichAttachments.safe_attachment?(_1) }
    return if doubtful.empty?

    doubtful.each(&:remove)
    rich.body = fragment.to_html
  end
end
