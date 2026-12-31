module Mailboxes
  # What an email says of the person who wrote it: their name, and what they put
  # under it. A guess, that a person reads again before it is saved.
  class Signature
    LINES = 12
    CLOSING = /\A(bien (à|a) (vous|toi)|cordialement|(très )?(belle|bonne) (journée|soirée|semaine|fin)|à (bientôt|très vite)|(meilleures |sincères )?salutations|amicalement|chaleureusement|(kind|best) regards|met vriendelijke groeten|merci)/i
    PHONE = %r{(?<![\w/])(?:\+|00|0)[\d][\d\s./()-]{6,18}\d(?!\w)}
    TOWN = /(?<!\w)(?:[BFL]\s?-\s?)?\d{4,5}\s+(\p{Lu}[\p{L}'’ -]{1,40})/
    WEB = %r{@|https?:|www\.|\.(?:be|org|com|eu|fr|net)\b}i
    GROUP = /\b(asbl|vzw|aisbl|srl|sprl|sa|scrl|fondation|association|asso|école|ecole|collège|college|lycée|institut|athénée|université|haute école|commune|ville|province|région|cpas|service|centre|ferme|pépinière|jardins?|collectif|coopérative|réseau|maison|parc|musée|bibliothèque|crèche|hôpital|club|comité|groupe|bureau|atelier|agence|syndicat|mairie|paroisse|scouts|la|le|les)\b/i
    # What makes a line the name of an organisation, not a sentence with « le ».
    NAMED_GROUP = Regexp.new(GROUP.source.delete_suffix("|la|le|les)\\b") + ")\\b", GROUP.options)
    SENTENCE = /[.!?:;,…]\z|\A(objet|sujet|subject|absente?|non disponible)\b|\.(pdf|docx?|xlsx?|jpe?g|png)\b/i
    # The history Outlook leaves under an answer: « De : … Envoyé : … ».
    QUOTED_FROM = /\A\W*(de|from|van|von)\W{0,4}:/i
    QUOTED_SENT = /\A\W*(envoyé|date|sent|verzonden|gesendet)\W{0,4}:/i
    MONTHS = /\A(janvier|février|mars|avril|mai|juin|juillet|août|septembre|octobre|novembre|décembre)\b/i
    # « Paul Durand - Ferme du Verger », « Paul Durand | Beauval ».
    BESIDE = /\s+[-–|]\s+/
    # « La Ferme des Tilleuls » is a place, « Lisa Ferme » is somebody.
    LEADING_GROUP = /\A(?:#{GROUP.source})/i

    def initialize(name:, text:)
      @name, @beside = name.to_s.squish.split(BESIDE, 2)
      @name = name.to_s.squish if @name.to_s.split.size < 2
      @beside = nil if @name == name.to_s.squish
      lines = text.to_s.lines.map(&:squish).compact_blank
      quoted = lines.each_index.find { |i| lines[i].match?(QUOTED_FROM) && lines[i + 1, 3].to_a.any? { _1.match?(QUOTED_SENT) } }
      @lines = lines.first(quoted || lines.size).last(LINES)
    end

    def to_h
      { first_name: person&.first, last_name: person&.last, organisation: organisation, phone: phone, city: city }
    end

    private

    def person
      return @person if defined?(@person)

      @person = split_name
    end

    def group? = @name.match?(LEADING_GROUP)

    # « Hélène Marchal », « Marchal, Hélène », « MARCHAL Hélène ».
    def split_name
      return if @name.blank? || group? || @name.match?(/[@\d]/)

      family, given = @name.split(",", 2).map(&:squish)
      return [ tidy(given), tidy(family) ] if given.present?

      words = @name.split
      shouted, others = words.partition { |w| w.length > 1 && w == w.upcase }
      return [ others.join(" "), tidy(shouted.join(" ")) ] if shouted.any? && others.any?

      [ tidy(words.first), tidy(words.drop(1).join(" ")).presence ]
    end

    def tidy(name) = name == name.upcase ? name.downcase.gsub(/(?<!\p{L})\p{L}/, &:upcase) : name

    # From their name on, or from the closing words.
    def block
      @block ||= begin
        start = (@lines.rindex { |l| named?(l) } if person) || @lines.rindex { |l| l.match?(CLOSING) }
        start ? @lines.drop(start) : []
      end
    end

    def named?(line)
      words = ContactDuplicates.words_of(person.compact.join(" "))
      words.size > 1 && (words - ContactDuplicates.words_of(line)).empty?
    end

    def organisation
      return @name if group?
      return @beside if @beside

      beside = block.first.to_s.split(/\s*[,|·]\s*|\s+[-–]\s+/).drop(1) if person && block.first && named?(block.first)
      [ *beside, *block.drop(1) ].find { |l| l.length.between?(3, 60) && l.split.many? && l.match?(NAMED_GROUP) && !l.match?(SENTENCE) && l.match?(/\A\p{Lu}/) && !l.match?(WEB) && !l.match?(/\d{4}/) && !l.match?(CLOSING) }
    end

    def phone = block.filter_map { |l| l[PHONE] }.find { |p| p.gsub(/\D/, "").length.between?(9, 13) && !enterprise_number?(p) }
    def city = block.filter_map { |l| l.gsub(PHONE, " ")[TOWN, 1] }.find { |c| !c.match?(MONTHS) }&.squish

    # « 0123.456.749 »: ten digits like a mobile phone, the last two check the others.
    def enterprise_number?(text)
      digits = text.gsub(/\D/, "")
      text.match?(/\A[01]\d{3}\D\d{3}\D\d{3}\z/) && 97 - (digits.first(8).to_i % 97) == digits.last(2).to_i
    end
  end
end
