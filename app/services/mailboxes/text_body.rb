module Mailboxes
  # The plain text of an email, cut in two: what the person wrote, and the
  # history their mail program added underneath.
  class TextBody
    INTRO = /\A(le|on|op|am|il|el)\b.{5,300}(a écrit|wrote|schreef|schrieb|ha scritto|escribió)\s*:?\z/im
    SEPARATOR = /\A(-{3,}\s*(Original Message|Message d'origine|Message original|Oorspronkelijk bericht)|_{20,})/i

    attr_reader :text, :quoted

    def initialize(body)
      lines = body.to_s.delete("\r").lines(chomp: true)
      cut = quote_start(lines)
      cut = nil if cut && lines.first(cut).join.blank?
      @text = lines.first(cut || lines.size).join("\n").strip
      @quoted = cut ? lines.drop(cut).join("\n").strip.presence : nil
    end

    private

    # An answer written BETWEEN the quoted lines is left as it is.
    def quote_start(lines)
      lines.each_index do |i|
        next if lines[i].blank?
        return i if lines[i].match?(SEPARATOR)
        # The introduction is often broken over two lines. A sentence just above
        # may look like its beginning (« On commence quand ? »): the last one wins.
        return (i..i + 2).select { |j| introduction?(lines, j) }.last if introduction?(lines, i)
        return i if lines[i].start_with?(">") && lines.drop(i).all? { |l| l.blank? || l.start_with?(">") }
      end
      nil
    end

    def introduction?(lines, i) = lines[i].present? && [ 1, 2, 3 ].any? { |n| lines[i, n].join(" ").squish.match?(INTRO) }
  end
end
