# v2: the « Déroulement » tab of an Academy session
# (`GET /api/v1/my/academy/sessions/:id/program`), read from `Academio::SessionProgram`.
class AcademySessionProgramResource
  class << self
    def call(page, program, writable:)
      activity = program.activity
      { academy_session_program: {
        id: page.list.id,
        project_id: activity.id,
        header: {
          session: AcademySessionResource.session(page),
          tabs: AcademySessionResource.tabs(page, !writable),
          settings: ("/app/academy/sessions/#{page.list.id}/settings" if writable)
        },
        writable: writable,
        shared: activity.program_shared,
        overview_url: "/app/academy/sessions/#{page.list.id}/overview",
        days: program.days.map { |d| day(d, program, page.list) },
        facilitator_candidates: (candidates(activity, program) if writable) || []
      } }
    end

    def item(item, facilitators)
      { id: item.id, day: item.day.iso8601, starts: item.starts, ends: item.ends, title: item.title,
        details_html: RichHtml.sanitized_html(item.details).presence, details_source: RichBodyWithAttachments.source_html(item.details),
        facilitator_ids: item.facilitator_ids & facilitators.map(&:id), facilitators: facilitators.map(&:display_name) }
    end

    # What participants and facilitators read in My Semisto; nil until the team shares it.
    def for_member(activity)
      return nil unless activity.program_shared

      program = Academio::SessionProgram.new(activity)
      days = program.days.select { |d| d.items.any? }
      return nil if days.empty?

      { days: days.map { |d| { date: d.date.iso8601, items: d.items.map { |i| item(i, program.facilitators_of(i)).slice(:id, :starts, :ends, :title, :details_html, :facilitators) } } } }
    end

    private

    def day(day, program, list)
      { date: day.date.iso8601, in_session: day.in_session,
        class_sessions: day.class_sessions.map { |r| class_session(r, day.date, list) },
        items: day.items.map { |i| item(i, program.facilitators_of(i)) } }
    end

    # The text written in the séance itself shows on its first day.
    def class_session(recording, date, list)
      entry = recording.recordable
      first = entry.starts_at.in_time_zone.to_date == date
      { id: recording.id, title: recording.title.to_s, url: "/app/academy/sessions/#{list.id}/classes/#{recording.id}",
        day_program_html: (RichHtml.sanitized_html(entry.day_program).presence if first) }
    end

    def candidates(activity, program)
      Contact.offerable_facilitators(activity.hub, activity.facilitator_ids | program.facilitators.keys).map { |c| { id: c.id, name: c.display_name } }
    end
  end
end
