module PlaybookHelper
  # Le corps d'une page du Playbook, prêt à lire. Un lien YouTube ou Vimeo posé
  # SEUL sur sa ligne devient la vidéo elle-même (lecteur intégré) ; un lien
  # au milieu d'une phrase reste un lien. L'adresse du lecteur est reconstruite
  # depuis l'identifiant de la vidéo, jamais recopiée du lien.
  def playbook_corps(page)
    html = page.body.to_s
    return html unless html.match?(/youtu\.?be|vimeo\.com/)

    fragment = Nokogiri::HTML::DocumentFragment.parse(html)
    fragment.css("a[href]").each do |lien|
      src = playbook_video_src(lien["href"]) or next
      bloc = lien.ancestors.find { |n| %w[p div].include?(n.name) }
      next unless bloc && bloc.text.strip == lien.text.strip

      cadre = Nokogiri::XML::Node.new("iframe", fragment.document)
      cadre["src"] = src
      cadre["title"] = lien.text.strip.presence || t("playbook.video")
      cadre["loading"] = "lazy"
      cadre["allow"] = "fullscreen; picture-in-picture"
      cadre["allowfullscreen"] = ""
      enveloppe = Nokogiri::XML::Node.new("div", fragment.document)
      enveloppe["class"] = "playbook-video"
      enveloppe.add_child(cadre)
      bloc.replace(enveloppe)
    end
    fragment.to_html.html_safe # rubocop:disable Rails/OutputSafety -- corps déjà assaini par ActionText ; seuls des <iframe> à adresse reconstruite sont ajoutés
  end

  def playbook_video_src(url)
    uri = URI.parse(url.to_s.strip)
    return unless uri.is_a?(URI::HTTP)

    hote = uri.host.to_s.downcase.delete_prefix("www.").delete_prefix("m.")
    id = case hote
    when "youtube.com" then Rack::Utils.parse_query(uri.query.to_s)["v"] || uri.path[%r{\A/(?:shorts|embed|live)/([\w-]{6,})}, 1]
    when "youtu.be" then uri.path.delete_prefix("/")
    when "vimeo.com", "player.vimeo.com" then uri.path[%r{(\d{5,})}, 1]
    end
    return unless id.to_s.match?(/\A[\w-]{5,}\z/)

    hote.include?("vimeo") ? "https://player.vimeo.com/video/#{id}" : "https://www.youtube-nocookie.com/embed/#{id}"
  rescue URI::InvalidURIError
    nil
  end
end
