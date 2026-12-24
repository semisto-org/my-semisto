module Mailboxes
  # The text of an email as the Mail space keeps it, light Markdown: `**bold**`,
  # `*italic*`, `- item` and `1. item`, sub-lists 3 spaces further. One line is one
  # paragraph. The editor reads it in the same way (`frontend/src/pages/mail/markup.ts`):
  # both are tested on the same examples (`test/fixtures/files/mail_markup.json`).
  class Markup
    Run = Struct.new(:text, :marks)
    Line = Struct.new(:runs)
    List = Struct.new(:ordered, :start, :items)
    Item = Struct.new(:runs, :lists)

    ITALIC = 1
    BOLD = 2
    ITEM = /\A([ \t]*)([-•*]|\d{1,3}[.)])[ \t]+(.*)\z/
    ESCAPED = '\\*-•.)'.freeze
    LINK = %r{https?://[^\s<]+[^\s<.,;:!?)\]'"]}

    def initialize(body)
      @body = body.to_s.delete("\r")
    end

    # What the person receives.
    def to_html = blocks.map { |b| b.is_a?(List) ? list_html(b) : "<div>#{runs_html(b.runs).presence || "<br>"}</div>" }.join("\n")

    # Its twin, for the programs that only show text.
    def to_text = blocks.flat_map { |b| b.is_a?(List) ? list_lines(b) : [ words(b.runs) ] }.join("\n")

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
        if (stars = rest.scan(/\*+/))
          before = line.byteslice(0, rest.pos - stars.bytesize)
          parts << { text: stars, stars: stars.size > 3 ? 0 : stars.size, marks: 0, opens: rest.check(/[^[:space:]]/), closes: before.match?(/[^[:space:]]\z/) }
        else
          parts << { text: rest.scan(/(?:\\[#{Regexp.escape(ESCAPED)}]|[^*])+/).gsub(/\\([#{Regexp.escape(ESCAPED)}])/, '\1'), stars: 0, marks: 0 }
        end
      end
      [ ITALIC, BOLD ].each { |mark| pair(parts, mark) }
      on = 0
      parts.each_with_object([]) do |part, runs|
        on ^= part[:marks]
        push(runs, part[:stars].positive? ? "*" * (part[:stars] - part[:marks]) : part[:text], on)
      end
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

    def self.push(runs, text, marks)
      return if text.empty?

      runs.last&.marks == marks ? runs.last.text += text : runs << Run.new(+text, marks)
    end

    # Runs written again as one line.
    def self.write(runs)
      words = runs.flat_map { |r| r.text.split(/([[:space:]]+)/).reject(&:empty?).map { |text| Run.new(text, r.marks) } }
      # A space takes a mark only when both its neighbours have it: `**a** b`, never `**a **b`.
      blank, written = words.each_with_index.partition { |word, _| word.text.match?(/\A[[:space:]]/) }
      blank.each { |word, i| word.marks = (written.reverse.find { |_, j| j < i }&.first&.marks || 0) & (written.find { |_, j| j > i }&.first&.marks || 0) }
      on = 0
      [ *words, Run.new("", 0) ].map do |word|
        stars = "*" * (on ^ word.marks)
        on = word.marks
        stars + word.text.gsub(/[\\*]/) { |c| "\\#{c}" }
      end.join
    end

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
      runs.map do |run|
        html = ERB::Util.html_escape(run.text).to_str.gsub(LINK) { |url| %(<a href="#{url}">#{url}</a>) }
        html = "<i>#{html}</i>" if run.marks & ITALIC != 0
        run.marks & BOLD != 0 ? "<b>#{html}</b>" : html
      end.join
    end

    def list_lines(list, depth = 0)
      list.items.each_with_index.flat_map do |item, i|
        [ "#{"   " * depth}#{list.ordered ? "#{list.start + i}." : "-"} #{words(item.runs)}", *item.lists.flat_map { |l| list_lines(l, depth + 1) } ]
      end
    end

    def words(runs) = runs.map(&:text).join
  end
end
