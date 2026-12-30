module PlaybookHelper
  # Le corps d'une page du Playbook, prêt à lire. Un lien YouTube ou Vimeo posé
  # SEUL sur sa ligne devient la vidéo elle-même (lecteur intégré) ; un lien
  # au milieu d'une phrase reste un lien. L'adresse du lecteur est reconstruite
  # depuis l'identifiant de la vidéo, jamais recopiée du lien.
  def playbook_corps(page)
    html = page.body.to_s
    return html unless html.match?(/youtu\.?be|vimeo\.com/)

    fragment = Nokogiri::HTML::DocumentFragment.parse(html)
    fragment.css("a[href]").each do |link|
      src = playbook_video_src(link["href"]) or next
      block = link.ancestors.find { |n| %w[p div].include?(n.name) }
      next unless block && block.text.strip == link.text.strip

      frame = Nokogiri::XML::Node.new("iframe", fragment.document)
      frame["src"] = src
      frame["title"] = link.text.strip.presence || t("playbook.video")
      frame["loading"] = "lazy"
      frame["allow"] = "fullscreen; picture-in-picture"
      frame["allowfullscreen"] = ""
      envelope = Nokogiri::XML::Node.new("div", fragment.document)
      envelope["class"] = "playbook-video"
      envelope.add_child(frame)
      block.replace(envelope)
    end
    fragment.to_html.html_safe # rubocop:disable Rails/OutputSafety -- corps déjà assaini par ActionText ; seuls des <iframe> à adresse reconstruite sont ajoutés
  end

  def playbook_video_src(url)
    uri = URI.parse(url.to_s.strip)
    return unless uri.is_a?(URI::HTTP)

    host = uri.host.to_s.downcase.delete_prefix("www.").delete_prefix("m.")
    id = case host
    when "youtube.com" then Rack::Utils.parse_query(uri.query.to_s)["v"] || uri.path[%r{\A/(?:shorts|embed|live)/([\w-]{6,})}, 1]
    when "youtu.be" then uri.path.delete_prefix("/")
    when "vimeo.com", "player.vimeo.com" then uri.path[%r{(\d{5,})}, 1]
    end
    return unless id.to_s.match?(/\A[\w-]{5,}\z/)

    host.include?("vimeo") ? "https://player.vimeo.com/video/#{id}" : "https://www.youtube-nocookie.com/embed/#{id}"
  rescue URI::InvalidURIError
    nil
  end
end
