# Durcissement Academy : le HTML d'un texte riche, tel qu'il sort de l'API.
#
# Le contenu stocké d'un ActionText est ce que le client a envoyé : l'éditeur
# de l'écran le nettoie à l'affichage, mais un client de l'API (un script, un
# agent, une autre interface) reçoit ce qu'on lui sert. On sert donc le HTML
# stocké PASSÉ AU CRIBLE D'ACTIONTEXT (mêmes balises et attributs que son rendu
# à l'écran), sans l'enveloppe `trix-content` de la mise en page : c'est la
# forme qu'un éditeur recharge, comme `corps_edition` de la Messagerie.
module RichHtml
  module_function

  def assaini(rich)
    html = rich.respond_to?(:body) ? rich.body&.to_html : rich
    return "" if html.blank?

    screening.sanitize(html.to_s, tags: liste.sanitizer_allowed_tags, attributes: liste.sanitizer_allowed_attributes).to_s.strip
  end

  def screening = (@screening ||= Rails::HTML5::SafeListSanitizer.new)
  def liste = (@selected_list ||= Class.new.include(ActionText::ContentHelper).new)
end
