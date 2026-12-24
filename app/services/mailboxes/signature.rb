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
    # « La Ferme des Tilleuls » is a place, « Lisa Ferme » is somebody.
    LEADING_GROUP = /\A(?:#{GROUP.source})/i

    def initialize(name:, text:)
      @name = name.to_s.squish
      @lines = text.to_s.lines.map(&:squish).compact_blank.last(LINES)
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
      words = ContactDoublons.mots_de(person.compact.join(" "))
      words.size > 1 && (words - ContactDoublons.mots_de(line)).empty?
    end

    def organisation
      return @name if group?

      beside = block.first.to_s.split(/\s*[,|·]\s*|\s+[-–]\s+/).drop(1) if person && block.first && named?(block.first)
      [ *beside, *block.drop(1) ].find { |l| l.length.between?(3, 60) && l.match?(GROUP) && l.match?(/\A\p{Lu}/) && !l.match?(WEB) && !l.match?(/\d{4}/) && !l.match?(CLOSING) }
    end

    def phone = block.filter_map { |l| l[PHONE] }.find { |p| p.gsub(/\D/, "").length.between?(9, 13) }
    def city = block.filter_map { |l| l.gsub(PHONE, " ")[TOWN, 1] }.first&.squish
  end
end
