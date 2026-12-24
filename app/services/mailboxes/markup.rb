module Mailboxes
  # The text of an email as the Mail space keeps it, light Markdown: `**bold**`,
  # `*italic*`, `[words](https://address)`, `- item` and `1. item`, sub-lists 3 spaces
  # further. An address on its own is written as it is. One line is one paragraph.
  # `![photo.jpg](attached 480)` shows the attached picture of that name, 480 pixels
  # wide; the width may be left out. The editor reads it in the same way
  # (`frontend/src/pages/mail/markup.ts`): both are tested on the same examples
  # (`test/fixtures/files/mail_markup.json`).
  class Markup
    Run = Struct.new(:text, :marks, :link, :picture)
    Picture = Struct.new(:name, :width)
    Line = Struct.new(:runs)
    List = Struct.new(:ordered, :start, :items)
    Item = Struct.new(:runs, :lists)

    ITALIC = 1
    BOLD = 2
    ITEM = /\A([ \t]*)([-•*]|\d{1,3}[.)])[ \t]+(.*)\z/
    ESCAPED = /\\([\\*\-•.)\[\]])/
    # An address written in a text, without the full stop after it.
    LINK = %r{https?://[^\s<]+[^\s<.,;:!?)\]'"]}
    TARGET = %r{(?:https?://|mailto:|tel:)(?:[^\s()<>]|\([^\s()<>]*\))+}i
    NAMED_LINK = /\[((?:\\.|[^\[\]\\])+)\]\((#{TARGET})\)/
    PICTURE = /!\[((?:\\.|[^\[\]\\])+)\]\(attached(?: (\d{1,4}))?\)/
    Word = Struct.new(:text, :marks, :link, :around, :picture) do
      def blank? = picture.nil? && text.match?(/\A[[:space:]]/)
    end
    private_constant :Word

    def initialize(body)
      @body = body.to_s.delete("\r")
    end

    # What the person receives. `pictures`: { name => the address of its bytes }; those
    # that are not there leave no trace.
    def to_html(pictures = {})
      @pictures = pictures
      blocks.map { |b| b.is_a?(List) ? list_html(b) : "<div>#{runs_html(b.runs).presence || "<br>"}</div>" }.join("\n")
    end

    # Its twin, for the programs that only show text.
    def to_text = blocks.flat_map { |b| b.is_a?(List) ? list_lines(b) : [ words(b.runs) ] }.join("\n")

    # The names of those the text shows.
    def pictures
      runs = ->(list) { list.items.flat_map { |i| i.runs + i.lists.flat_map(&runs) } }
      blocks.flat_map { |b| b.is_a?(List) ? runs.(b) : b.runs }.filter_map { |r| r.picture&.name }.uniq
    end

    def blocks
      # The lists the line above is in, the outermost first.
      open = []
      @body.split("\n", -1).each_with_object([]) do |line, found|
        spaces, marker, text = line.match(ITEM)&.captures
        if marker.nil?
          open = []
          found << Line.new(self.class.inline(line))
          next
        end
        indent = spaces.gsub("\t", "    ").length
        ordered = marker.match?(/\d/)
        item = Item.new(self.class.inline(text), [])
        open.pop while open.size > 1 && indent < open.last.first
        above, list = open.last
        next list.items << item if list && indent < above + 2 && list.ordered == ordered

        added = List.new(ordered, ordered ? marker.to_i : 1, [ item ])
        open.pop unless list && indent >= above + 2
        (open.last ? open.last.last.items.last.lists : found) << added
        open << [ indent, added ]
      end
    end

    # Stars switch bold (two) and italic (one) on and off; those without a match stay stars.
    def self.inline(line)
      parts = []
      rest = StringScanner.new(line)
      until rest.eos?
        if rest.scan(NAMED_LINK)
          read(rest[1], parts, canonical(rest[2]))
        elsif rest.scan(PICTURE)
          parts << { text: "", stars: 0, marks: 0, picture: Picture.new(rest[1].gsub(ESCAPED, '\1'), rest[2]&.to_i) }
        elsif (stars = rest.scan(/\*+/))
          parts << starred(stars, rest)
        else
          parts << written(rest.scan(/(?:#{ESCAPED}|[^*\[!]|(?!#{NAMED_LINK})\[|(?!#{PICTURE})!)+/))
        end
      end
      [ ITALIC, BOLD ].each { |mark| pair(parts, mark) }
      on = 0
      parts.each_with_object([]) do |part, runs|
        on ^= part[:marks]
        next runs << Run.new("", 0, nil, part[:picture]) if part[:picture]

        push(runs, part[:stars].positive? ? "*" * (part[:stars] - part[:marks]) : part[:text], on, part[:link])
      end
    end

    # The words of a link.
    def self.read(words, parts, link)
      rest = StringScanner.new(words)
      until rest.eos?
        stars = rest.scan(/\*+/)
        parts << (stars ? starred(stars, rest, inside: true) : written(rest.scan(/(?:#{ESCAPED}|[^*])+/))).merge(link: link)
      end
    end
    private_class_method :read

    def self.written(text) = { text: text.gsub(ESCAPED, '\1'), stars: 0, marks: 0 }
    private_class_method :written

    # `inside` a link, its brackets are the neighbours.
    def self.starred(stars, rest, inside: false)
      before = rest.string.byteslice(0, rest.pos - stars.bytesize)
      { text: stars, stars: stars.size > 3 ? 0 : stars.size, marks: 0,
        opens: rest.check(/[^[:space:]]/) || (inside && rest.eos?), closes: before.match?(/[^[:space:]]\z/) || (inside && before.empty?) }
    end
    private_class_method :starred

    def self.canonical(link) = link.gsub("(", "%28").gsub(")", "%29")

    # As one reads it: « odile@exemple.org », not « mailto:odile@exemple.org ».
    def self.shown_address(link) = link.sub(/\A(mailto|tel):/i, "")

    # The words are the address: nothing more to say.
    def self.bare?(text, link)
      text.strip.chomp("/") == shown_address(link).chomp("/") && (link.match?(/\A(mailto|tel):/i) || text.strip.match?(/\A#{LINK}\z/))
    end

    def self.pair(parts, mark)
      from = nil
      parts.each do |part|
        next if (part[:stars] & mark).zero?

        if from && part[:closes]
          from[:marks] |= mark
          part[:marks] |= mark
          from = nil
        elsif from.nil? && part[:opens]
          from = part
        end
      end
    end
    private_class_method :pair

    def self.push(runs, text, marks, link = nil)
      return if text.empty?

      last = runs.last
      last && last.picture.nil? && last.marks == marks && last.link == link ? last.text += text : runs << Run.new(+text, marks, link)
    end

    # Runs written again as one line.
    def self.write(runs)
      words = runs.flat_map { |r| r.picture ? [ Word.new("", 0, nil, 0, r.picture) ] : r.text.split(/([[:space:]]+)/).reject(&:empty?).map { |text| Word.new(text, r.marks, r.link, r.marks) } }
      settle(words)
      on = 0
      line = +""
      to = lambda do |marks|
        line << "*" * (on ^ marks)
        on = marks
      end
      [ nil, *words, Word.new("", 0, nil, 0) ].each_cons(2) do |last, word|
        if last&.link != word.link
          if last&.link
            to.(last.around)
            line << "](#{last.link})"
          end
          to.(word.around)
          line << "[" if word.link
        end
        to.(word.marks)
        next line << "![#{word.picture.name.gsub(/[\\*\[\]]/) { |c| "\\#{c}" }}](attached#{" #{word.picture.width}" if word.picture.width})" if word.picture

        line << word.text.gsub(word.link ? /[\\*\[\]]/ : /[\\*]|\](?=\()/) { |c| "\\#{c}" }
      end
      line
    end

    # A space is in a link, or takes a mark, only when both its neighbours do:
    # `**a** b`, never `**a **b`. The marks of a whole link stay around it.
    def self.settle(words)
      beside = words.each_index.map { |i| [ words[0...i].reverse.find { |w| !w.blank? }, words[i + 1..].find { |w| !w.blank? } ] }
      spaces = words.zip(beside).select { |word, _| word.blank? }
      spaces.each { |word, sides| word.link = nil unless sides.all? { |w| w && w.link == word.link } }
      words.chunk_while { |a, b| a.link == b.link }.select { |chunk| chunk.first.link }.each do |chunk|
        around = chunk.reject(&:blank?).map(&:marks).reduce(BOLD | ITALIC, :&)
        next chunk.each { |w| w.link = nil } if bare?(chunk.map(&:text).join, chunk.first.link)

        chunk.each { |w| w.around = around }
      end
      spaces.each do |word, sides|
        word.marks = sides.map { |w| w.nil? ? 0 : word.link ? w.marks : w.around }.reduce(:&)
        word.around = word.marks unless word.link
      end
    end
    private_class_method :settle

    # A line that only looks like an item of a list is not one.
    def self.write_line(runs) = write(runs).sub(/\A([ \t]*)([-•])(?=[ \t])/, '\1\\\\\2').sub(/\A([ \t]*\d{1,3})([.)])(?=[ \t])/, '\1\\\\\2')

    private

    LIST_STYLE = "margin:0;padding-left:1.6em".freeze
    private_constant :LIST_STYLE

    def list_html(list)
      tag = list.ordered ? "ol" : "ul"
      items = list.items.map { |item| "<li>#{runs_html(item.runs)}#{item.lists.map { |l| list_html(l) }.join}</li>" }
      "<#{tag}#{%( start="#{list.start}") if list.ordered && list.start != 1} style=\"#{LIST_STYLE}\">#{items.join}</#{tag}>"
    end

    def runs_html(runs)
      runs.chunk_while { |a, b| a.link == b.link }.map do |chunk|
        link = chunk.first.link
        html = chunk.map { |run| run_html(run) }.join
        link ? %(<a href="#{ERB::Util.html_escape(link)}">#{html}</a>) : html
      end.join
    end

    def picture_html(picture)
      source = @pictures[picture.name] or return ""
      %(<img src="#{ERB::Util.html_escape(source)}" alt="#{ERB::Util.html_escape(picture.name)}"#{%( width="#{picture.width}") if picture.width} style="max-width:100%;height:auto">)
    end

    def run_html(run)
      return picture_html(run.picture) if run.picture

      html = ERB::Util.html_escape(run.text).to_str
      html = html.gsub(LINK) { |url| %(<a href="#{url}">#{url}</a>) } unless run.link
      html = "<i>#{html}</i>" if run.marks & ITALIC != 0
      run.marks & BOLD != 0 ? "<b>#{html}</b>" : html
    end

    def list_lines(list, depth = 0)
      list.items.each_with_index.flat_map do |item, i|
        [ "#{"   " * depth}#{list.ordered ? "#{list.start + i}." : "-"} #{words(item.runs)}", *item.lists.flat_map { |l| list_lines(l, depth + 1) } ]
      end
    end

    # Without the formatting, the address of a link follows its words.
    def words(runs)
      runs.chunk_while { |a, b| a.link == b.link }.map do |chunk|
        text, link = chunk.map { |r| r.picture ? "[image : #{r.picture.name}]" : r.text }.join, chunk.first.link
        link && !self.class.bare?(text, link) ? "#{text} (#{self.class.shown_address(link)})" : text
      end.join
    end
  end
end
