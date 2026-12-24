module Mailboxes
  # A formatted email, a draft of Gmail for instance, as the light Markdown the
  # Mail space writes in (`Markup`): bold, italic, lists, links and
  # attached pictures stay, what is
  # quoted takes a « > ». The rest of the formatting goes.
  class MarkupFromHtml
    BLOCKS = %w[address article blockquote center dd div dl dt fieldset footer form h1 h2 h3 h4 h5 h6 header hr li main nav ol p pre section table tbody td tfoot th thead tr ul].to_set.freeze
    # Cells of a line stay on it.
    CELLS = %w[td th].freeze
    IGNORED = %w[style script head title template].freeze

    # `pictures`: { Content-ID => name of the file } of those that travel with it.
    def initialize(html, pictures: {})
      @html = html.to_s
      @pictures = pictures
    end

    def to_s
      @lines = []
      @runs = []
      @lists = []
      walk(Nokogiri::HTML5.fragment(@html), 0)
      close
      @lines.join("\n").gsub(/\n{3,}/, "\n\n").strip
    rescue ArgumentError
      # Nested beyond reason: the plain part of the email says the same.
      ""
    end

    private

    def walk(node, marks) = node.children.each { |child| child.text? ? add(child.text, marks) : element(child, marks) }

    def element(node, marks)
      return if !node.element? || IGNORED.include?(node.name)
      return close(always: true) if node.name == "br"
      return walk(node, marked(node, marks)).then { add(" ", marks) } if CELLS.include?(node.name)

      return picture(node) if node.name == "img"
      return linked(node, marks) if node.name == "a" && @link.nil?

      block = BLOCKS.include?(node.name)
      close if block
      case node.name
      when "ul", "ol" then list(node, marks)
      when "li" then item(node, marks)
      when "blockquote" then quote(node, marks)
      when "p" then paragraph(node, marks)
      else walk(node, marked(node, marks))
      end
      close if block
    end

    def marked(node, marks)
      style = node["style"].to_s.downcase
      marks |= Markup::BOLD if %w[b strong h1 h2 h3 h4].include?(node.name) || style.match?(/font-weight:\s*(bold|[6-9]00)/)
      marks |= Markup::ITALIC if %w[i em].include?(node.name) || style.match?(/font-style:\s*italic/)
      marks &= ~Markup::BOLD if style.match?(/font-weight:\s*(normal|[1-5]00)/)
      marks &= ~Markup::ITALIC if style.match?(/font-style:\s*normal/)
      marks
    end

    def linked(node, marks)
      link = Markup.canonical(node["href"].to_s.strip.gsub(/\s/, "%20"))
      @link = link if link.match?(/\A#{Markup::TARGET}\z/)
      walk(node, marked(node, marks))
    ensure
      @link = nil
    end

    def picture(node)
      name = @pictures[CGI.unescape(node["src"].to_s.strip[/\Acid:(.+)\z/im, 1].to_s)] or return
      width = (node["width"].presence || node["style"].to_s[/(?<![\w-])width:\s*(\d+)px/i, 1]).to_i
      @runs << Markup::Run.new("", 0, nil, Markup::Picture.new(name, width.between?(1, 9999) ? width : nil))
    end

    def add(text, marks)
      text = text.gsub(/[ \t\r\n\u00a0]+/, " ")
      text = text.lstrip if @runs.empty? || @runs.last.text.end_with?(" ")
      Markup.push(@runs, text, marks, @link)
    end

    # The end of a line. An item of a list is one line: what follows in it goes on.
    def close(always: false)
      return add(" ", 0) if @item
      return if @runs.empty? && !always

      @lines << Markup.write_line(written)
      @runs = []
    end

    def close_item
      @lines << @item + Markup.write(written)
      @item = nil
      @runs = []
    end

    def written = @runs.each { |r| r.text = r.text.rstrip if r.equal?(@runs.last) }

    def list(node, marks)
      close_item if @item && @runs.any?
      @item = nil
      @lists.push({ ordered: node.name == "ol", number: node["start"].to_i.nonzero? || 1 })
      walk(node, marked(node, marks))
      @lists.pop
    end

    def item(node, marks)
      list = @lists.last or return walk(node, marked(node, marks))
      @item = "#{"   " * (@lists.size - 1)}#{list[:ordered] ? "#{list[:number]}." : "-"} "
      list[:number] += 1
      walk(node, marked(node, marks))
      @item ? close_item : close
    end

    def quote(node, marks)
      from = @lines.size
      walk(node, marked(node, marks))
      close
      @lines[from..] = @lines.drop(from).map { |l| "> #{l}" } if node["type"] == "cite" || node["class"].to_s.include?("gmail_quote")
    end

    # Mail programs leave a space around a paragraph, unless it says otherwise.
    def paragraph(node, marks)
      apart = @lists.empty? && !node["style"].to_s.match?(/margin(-bottom)?:\s*0/i)
      @lines << "" if apart && @lines.any? && @lines.last.present?
      walk(node, marked(node, marks))
      close
      @lines << "" if apart
    end
  end
end
