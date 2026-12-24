# The collective's register of decisions (Michael, 2026-12-24): every decision of
# every meeting this viewer sees, each once (`MeetingDecisionReader`), newest
# first. Read only; writing goes through the decision of its meeting.
class DecisionRegister
  Item = Data.define(:entry, :record, :text, :subject, :outcome, :pole, :meeting_pole)

  attr_reader :hub, :viewer

  def initialize(hub:, viewer:)
    @hub = hub
    @viewer = viewer
  end

  def items
    @items ||= entries.flat_map do |entry|
      MeetingDecisionReader.lines(entry).map do |line|
        subject, outcome = line.record ? [ line.record.subject, line.record.outcome ] : MeetingDecisionReader.split(line.text)
        Item.new(entry: entry, record: line.record, text: line.text, subject: subject, outcome: outcome,
                 pole: line.record&.pole || pole_of(entry), meeting_pole: pole_of(entry))
      end
    end
  end

  def search(query)
    words = I18n.transliterate(query.to_s.downcase).split
    return items if words.empty?

    items.select do |i|
      haystack = I18n.transliterate([ i.text, i.entry.recording.title, i.record&.owner&.display_name, i.pole&.label ].compact.join(" ").downcase)
      words.all? { |w| haystack.include?(w) }
    end
  end

  private

  # The event's pole, else its project's.
  def pole_of(entry)
    bucket = entry.recording.bucket
    entry.pole || (bucket.pole if bucket.is_a?(Project))
  end

  def entries
    visible = Recording.visible_to(viewer, hub).active.where(recordable_type: "ScheduleEntry")
    with_minutes = ActionText::RichText.where(record_type: "ScheduleEntry", name: "minutes").select(:record_id)
    scope = ScheduleEntry.where(id: visible.select(:recordable_id)).where.not(starts_at: nil)
    scope.where(id: with_minutes).or(scope.where(id: MeetingDecision.select(:schedule_entry_id)))
         .includes(:meeting_type, :pole, :rich_text_minutes, recording: :bucket, register_decisions: %i[owner pole superseded_by])
         .order(starts_at: :desc)
  end
end
