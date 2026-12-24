# The decisions of ONE meeting, each of them once (Michael, 2026-12-24).
#
# They live in two places: recorded during the meeting (`MeetingDecision`), and
# written in the « Décisions » section of the minutes, where Nova repeats the
# recorded ones in her own words. Removing exact duplicates was not enough: a
# board meeting showed its four decisions eight times. The recorded one wins, a
# line of the minutes that says the same thing is dropped, and what is no
# decision at all (« Restent ouverts : … », « Quatre décisions ont été
# enregistrées : ») never enters the register.
#
# We still QUOTE: a line that stays is shown as it was written.
class MeetingDecisionReader
  # `record` is nil for a line that only exists in the minutes.
  Line = Data.define(:record, :text)

  # The heading that opens the section: « Décisions », « Nos décisions prises »,
  # « Décisions et suites ». A subject that merely mentions one (« Sur la
  # décision d'annuler le cursus ») is a discussion.
  HEADING = /\A\W*(?:\d+\W+)?(?:(?:les|nos|toutes|principales)\s+)*(?:d[ée]cisions\b|d[ée]cision(?:\s+prise)?\W*\z)/i

  # Written under the right heading, and still not a decision.
  NOT_A_DECISION = Regexp.union(
    /\A(?:aucune|pas de) d[ée]cision/i,
    /\Areste(?:nt)?\s+(?:ouvert|en suspens|[àa] )/i,
    /\A(?:une|deux|trois|quatre|cinq|six|sept|huit|neuf|dix|\d+|les|ces|plusieurs)\s+(?:autres\s+)?d[ée]cisions?\b.{0,60}\b(?:enregistr|consign|ajout)[ée]/i,
    /:\z/
  )
  # Longer than this is the account of a discussion, not what was decided.
  TOO_LONG = 500

  STOP_WORDS = %w[les des une est pas aux par pour dans sur qui que son ses nos leur avec cette ces sont ont plus vers entre chez comme mais donc
                  the lors sous sera fait etre avoir elle ils nous vous tout tous toute toutes].to_set.freeze

  attr_reader :entry

  def self.lines(entry) = new(entry).lines

  def initialize(entry)
    @entry = entry
  end

  # Recorded ones first, in their order, then what only the minutes say.
  def lines
    records = entry.association(:register_decisions).loaded? ? entry.register_decisions : entry.register_decisions.to_a
    known = records.flat_map { |d| [ d.to_line, d.minutes_line ].compact.map { |t| words(t) } }
    from_minutes = written.filter_map do |text|
      w = words(text)
      next if known.any? { |k| same?(k, w) }

      known << w
      Line.new(record: nil, text: text)
    end
    records.reject(&:dismissed?).map { |d| Line.new(record: d, text: d.to_line) } + from_minutes
  end

  # A line of the minutes as the two fields of a recorded decision.
  def self.split(text)
    head, tail = text.split(/\s+:\s+/, 2)
    return [ head, tail ] if tail.present? && head.length <= 80
    return [ text, nil ] if text.length <= MeetingDecision::SUBJECT_MAX

    first = text[/\A.{10,#{MeetingDecision::SUBJECT_MAX}}?[.!?](?=\s)/m]
    return [ first, text.delete_prefix(first).strip ] if first

    [ text.truncate(MeetingDecision::SUBJECT_MAX, separator: " ", omission: "…"), text ]
  end

  private

  # Read once per version of the minutes: the register goes through every meeting
  # of the hub.
  def written
    rich = entry.rich_text_minutes
    return [] if rich.nil?
    return extract unless rich.persisted? && !rich.changed?

    Rails.cache.fetch([ "meeting-decision-lines", 1, rich.id, rich.updated_at.to_f ], expires_in: 30.days) { extract }
  end

  # Down the ActionText fragment to the heading, then the bullets (or, failing
  # that, the paragraphs) until the next heading.
  def extract
    return [] unless entry.minutes?

    inside = false
    items = []
    paragraphs = []
    Nokogiri::HTML.fragment(entry.minutes.body.to_html).children.each do |node|
      next unless node.element?

      if node.name.match?(/\Ah[1-6]\z/)
        break if inside

        inside = node.text.squish.match?(HEADING)
      elsif inside
        node.name.in?(%w[ul ol]) ? items.concat(node.css("li").map(&:text)) : paragraphs << node.text
      end
    end
    (paragraphs + items).filter_map { |t| clean(t) }
  end

  def clean(text)
    text = text.squish
    return if text.blank? || text.length > TOO_LONG || text.match?(NOT_A_DECISION)

    text.sub(/\s*;\z/, "").upcase_first
  end

  def words(text)
    I18n.transliterate(text.to_s.downcase).scan(/[a-z]{3,}|\d+/).reject { |w| STOP_WORDS.include?(w) }.map { |w| w[0, 6] }.to_set
  end

  # Two wordings of one decision share most of the words of the shorter one. A
  # very short one has to be found whole: « Semisto Day » is everywhere.
  def same?(one, other)
    small, large = [ one, other ].sort_by(&:size)
    return one == other if small.empty?

    (small & large).size >= (small.size < 5 ? small.size : small.size * 0.6)
  end
end
