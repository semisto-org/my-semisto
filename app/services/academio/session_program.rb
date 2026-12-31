module Academio
  # The programme of an Academy session, by calendar day: every day a séance covers
  # (a five-day séance gives five days), plus any day that still holds moments after
  # the dates moved. Read by the « Déroulement » tab and by the member side.
  class SessionProgram
    # A séance entered with a wrong end date must not draw a year of empty days.
    MAX_DAYS = 62

    Day = Data.define(:date, :in_session, :class_sessions, :items)

    attr_reader :activity

    # `class_sessions`: the ScheduleEntry recordings the reader may see.
    def initialize(activity, class_sessions: MySemisto::AcademySessions.for(activity))
      @activity = activity
      @class_sessions = class_sessions.reject { |r| r.recordable.starts_at.nil? || r.recordable.cancelled? }
    end

    def days
      @days ||= (by_day.keys | items.keys).sort.map { |d| Day.new(date: d, in_session: by_day.key?(d), class_sessions: by_day[d] || [], items: items[d] || []) }
    end

    def facilitators
      @facilitators ||= activity.hub.contacts.where(id: items.values.flatten.flat_map(&:facilitator_ids).uniq).index_by(&:id)
    end

    def facilitators_of(item) = item.facilitator_ids.filter_map { |id| facilitators[id] }

    private

    def items = @items ||= activity.session_program_items.in_order.with_rich_text_details.to_a.group_by(&:day)

    def by_day
      @by_day ||= @class_sessions.each_with_object({}) do |recording, days|
        dates_of(recording.recordable).each { |d| (days[d] ||= []) << recording }
      end
    end

    def dates_of(entry)
      from = entry.starts_at.in_time_zone.to_date
      to = (entry.ends_at || entry.starts_at).in_time_zone.to_date
      (from..[ from, to ].max).first(MAX_DAYS)
    end
  end
end
