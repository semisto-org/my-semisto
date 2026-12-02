# Durcissement Academy : le HTML d'un texte riche, tel qu'il sort de l'API.
#
# Le contenu stocké d'un ActionText est ce que le client a envoyé : l'éditeur
# de l'écran le nettoie à l'affichage, mais un client de l'API (un script, un
# agent, une autre interface) reçoit ce qu'on lui sert. On sert donc le HTML
# stocké PASSÉ AU CRIBLE D'ACTIONTEXT (mêmes balises et attributs que son rendu
# à l'écran), sans l'enveloppe `trix-content` de la mise en page : c'est la
# forme qu'un éditeur recharge, comme `corps_edition` de la Messagerie.
module HtmlRiche
  module_function

  def assaini(riche)
    html = riche.respond_to?(:body) ? riche.body&.to_html : riche
    return "" if html.blank?

    criblage.sanitize(html.to_s, tags: liste.sanitizer_allowed_tags, attributes: liste.sanitizer_allowed_attributes).to_s.strip
  end

  def criblage = (@criblage ||= Rails::HTML5::SafeListSanitizer.new)
  def liste = (@liste ||= Class.new.include(ActionText::ContentHelper).new)
end
