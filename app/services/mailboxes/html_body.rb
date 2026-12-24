module Mailboxes
  # The formatted body of an email, made fit for our page. It was written by a
  # stranger, so three walls stand one behind the other: the list of allowed tags
  # and attributes below, a policy that forbids scripts (`POLICY`), and the
  # sandboxed frame the screen shows it in.
  class HtmlBody
    DROPPED = %w[script noscript iframe frame frameset object embed applet form input button textarea select option meta base link title
                 svg math audio video source track template portal].freeze
    KEPT = %w[a abbr address article aside b bdi bdo big blockquote body br caption center cite code col colgroup dd del details dfn div dl dt em
              figcaption figure font footer h1 h2 h3 h4 h5 h6 head header hr html i img ins kbd li main mark nav ol p pre q s samp section small span
              strike strong style sub summary sup table tbody td tfoot th thead time tr tt u ul var wbr].freeze
    ATTRIBUTES = %w[align alt background bgcolor border cellpadding cellspacing class color cols colspan dir face height href hspace id lang
                    name nowrap role rowspan rows size span src start style summary title type valign vspace width].freeze
    # No script, no form, no frame. Pictures from anywhere: a newsletter is made of them.
    POLICY = "default-src 'none'; img-src 'self' https: http: data:; style-src 'unsafe-inline'; font-src 'self' data:; form-action 'none'; base-uri 'none'".freeze

    # What the usual mail programs put around the message being answered.
    QUOTES = ".gmail_quote_container, .gmail_quote, .yahoo_quoted, .protonmail_quote, .moz-cite-prefix, #divRplyFwdMsg, #appendonsend, " \
             "#mail-editor-reference-message-container, blockquote[type=cite]".freeze
    FORWARDED = /\A\s*-{5,}\s*(Forwarded message|Message transféré|Message transfere|Doorgestuurd bericht)/i

    # `attachment_url` turns a Content-ID into the address of the picture, or nil.
    def initialize(html, attachment_url: ->(_content_id) { })
      @doc = Nokogiri::HTML5(html.to_s, max_tree_depth: 1_000)
      @attachment_url = attachment_url
    rescue ArgumentError # nested beyond reason: the text version is shown
      @doc = nil
    end

    # nil when nothing readable is left. A whole document, ready for the frame.
    def to_s
      return nil if @doc.nil? || (body = @doc.at_css("body")).nil?

      clean(@doc.root)
      return nil if body.text.blank? && body.at_css("img").nil?

      fold_quote(body)
      styles = @doc.css("style").map { |s| s.remove.text }.join("\n").gsub(%r{</?style}i, "")
      "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\" content=\"#{POLICY}\">" \
        "<style>#{styles}</style></head>#{body.to_html}</html>"
    end

    # As it leaves again, in another email: its whole history unfolded. nil when nothing is left.
    def to_forward
      return nil if @doc.nil? || (body = @doc.at_css("body")).nil?

      clean(@doc.root)
      return nil if body.text.blank? && body.at_css("img").nil?

      styles = @doc.css("style").map { |s| s.remove.text }.join("\n").gsub(%r{</?style}i, "")
      body.name = "div"
      "#{"<style>#{styles}</style>" if styles.present?}#{body.to_html}"
    end

    private

    def clean(root)
      root.traverse do |node|
        if node.comment? || node.processing_instruction? then node.remove
        elsif node.element? then clean_element(node)
        end
      end
    end

    def clean_element(node)
      name = node.name.downcase
      return node.remove if DROPPED.include?(name)
      # An unknown tag (Outlook's `o:p`) goes, what it holds stays.
      return node.replace(node.children) unless KEPT.include?(name)

      node.attribute_nodes.each { |a| a.remove unless ATTRIBUTES.include?(a.node_name.downcase) }
      case name
      when "a" then clean_link(node)
      when "img" then clean_image(node)
      else %w[href src].each { |a| node.remove_attribute(a) }
      end
    end

    def clean_link(node)
      href = node["href"].to_s.strip
      return node.remove_attribute("href") unless href.match?(%r{\A(https?://|mailto:|tel:)}i)

      node["href"] = href
      node["target"] = "_blank"
      node["rel"] = "noopener noreferrer"
    end

    def clean_image(node)
      src = node["src"].to_s.strip
      # A one-pixel picture only tells the sender that we opened the email.
      return node.remove if %w[width height].any? { |side| node[side].to_s.match?(/\A\s*[01](px)?\s*\z/) }

      if (content_id = src[/\Acid:(.+)\z/im, 1])
        url = @attachment_url.call(CGI.unescape(content_id))
        return node.remove if url.nil?

        node["src"] = url
      elsif !src.match?(%r{\A(https?://|data:image/(png|jpe?g|gif|webp);)}i)
        return node.remove
      end
      node["referrerpolicy"] = "no-referrer"
    end

    # The history a reply drags along, behind « ··· ». Never when it is all there
    # is, nor for a forwarded message: that one IS the message.
    def fold_quote(body)
      quote = body.css(QUOTES).find { |node| !node.text.match?(FORWARDED) }
      return if quote.nil?

      quote = quote.parent while quote.parent.name != "body" && quote.parent.children.all? { |c| c == quote || c.text.blank? }
      following = [ quote ]
      # Outlook and Thunderbird only mark the beginning: the rest follows it.
      if quote["id"].to_s.match?(/divRplyFwdMsg|appendonsend/) || quote["class"].to_s.include?("moz-cite-prefix")
        while (node = following.last.next_sibling) do following << node end
      end
      quoted = following.sum { |n| n.text.squish.length }
      return if quoted.zero? || body.text.squish.length - quoted < 2

      # The blank lines left before it would only push it away.
      while (blank = quote.previous_sibling) && (blank.name == "br" || blank.text.blank?) && (blank.text? || blank.name == "br") do blank.remove end
      details = @doc.create_element("details", class: "ms-quote")
      details.add_child(@doc.create_element("summary", "···", title: "Afficher l'échange précédent"))
      quote.add_previous_sibling(details)
      following.each { |node| details.add_child(node) }
    end
  end
end
