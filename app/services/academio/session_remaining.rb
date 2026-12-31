module Academio
  # « Ce qu'il reste à faire pour cette étape », on the overview of a session
  # (mock-up of 2026-12-30). Nothing is stored: every line is read from what
  # already exists (registrations, payments, séances, programme, tasks) and
  # disappears by itself once it is done. The screen writes the sentences; here
  # is only what, how many, since when, and where to do it.
  class SessionRemaining
    # A session that starts within this delay must be confirmed or given up.
    CONFIRM_LEAD = 21
    # The programme of a séance this close should be written.
    PROGRAM_LEAD = 45
    # A task due within this delay belongs to « what remains now ».
    TASK_LEAD = 14
    TASKS_MAX = 3

    ALIVE = %w[preparing open confirmed running].freeze

    # `class_sessions`: the ScheduleEntry recordings the person may see, by start.
    def initialize(header, class_sessions:, now: Time.current)
      @header = header
      @activity = header.activity
      @class_sessions = class_sessions.reject { |r| r.recordable.cancelled? || r.recordable.starts_at.nil? }
      @now = now
      @today = now.to_date
    end

    def items
      return [ refunds ].compact if stage == "cancelled"
      return [] if stage == "closed"

      found = []
      found.push(price, place, class_session) if stage == "preparing" || stage == "open"
      found.push(opening) if stage == "preparing"
      found.push(session_to_confirm) if %w[preparing open].include?(stage)
      found.push(registrations_to_confirm, stale_registrations) if ALIVE.include?(stage)
      found.push(late_payments, attendance)
      found.push(program) if ALIVE.include?(stage)
      found.concat(tasks)
      found.push(closing) if stage == "done"
      found.compact
    end

    # Open tasks of the session that no line above shows.
    def other_tasks = [ @header.open_tasks_count.to_i - tasks.size, 0 ].max

    private

    def stage = @header.stage

    def item(kind, screen, late: false, **data)
      { kind: kind, late: late, count: nil, cents: nil, date: nil, title: nil, people: [], url: screen && ReactLinks.session(@header.list.id, screen.presence) }.merge(data)
    end

    # ── The session itself ────────────────────────────────────────────────

    def price
      priced = @header.list.children.where(recordable_type: "ParticipantCategory").active.exists?
      item("price", "pricing") unless priced
    end

    def place = @activity.training_location_id ? nil : item("place", "settings")
    def class_session = @class_sessions.any? ? nil : item("seance", "classes/new")
    def opening = @activity.registration_mode == "open" ? nil : item("opening", "settings")

    def session_to_confirm
      first = @activity.academy_first_day
      return if first.nil? || first < @today || first > @today + CONFIRM_LEAD

      item("confirm_session", "settings", date: first.iso8601)
    end

    def closing = item("closing", "finances")

    # ── The registrations ─────────────────────────────────────────────────

    def enrolled = @enrolled ||= @header.enrolled

    # Deposit received, or nothing to pay: the place is taken, the person waits for our word.
    def registrations_to_confirm
      waiting = enrolled.select { |pa| pa.status == "registered" && !pa.awaiting_deposit? }
      item("confirm_registrations", "", count: waiting.size, date: waiting.map(&:created_at).min.to_date.iso8601, url: list_url("confirm")) if waiting.any?
    end

    def stale_registrations
      stale = enrolled.count { |pa| pa.stale_deposit?(@now) }
      item("stale_registrations", "", late: true, count: stale, url: list_url("process")) if stale.positive?
    end

    # What should already have arrived, stale registrations aside (they have their own line).
    def late_payments
      late = enrolled.reject { |pa| ALIVE.include?(stage) && pa.stale_deposit?(@now) }.filter_map { |pa| late_cents(pa) }
      item("late_payments", "", late: true, count: late.size, cents: late.sum, url: list_url("collect")) if late.any?
    end

    # With a payment plan, only its overdue instalments are late.
    def late_cents(participant)
      return LatePayments.late_cents(participant, @activity, @now) unless participant.payment_plan

      overdue = participant.payment_plan.payment_installments.select { |i| i.overdue?(@today) }.sum(&:remaining_cents)
      overdue if overdue.positive?
    end

    def refunds
      paid = @header.participants.select { |pa| pa.paid_cents.positive? }
      item("refunds", "", late: true, count: paid.size, cents: paid.sum(&:paid_cents), url: list_url(nil)) if paid.any?
    end

    def list_url(filter) = "#{ReactLinks.session(@header.list.id)}#{"?filter=#{filter}" if filter}"

    # ── The séances ───────────────────────────────────────────────────────

    # Past séances nobody was marked for, present or absent.
    def attendance
      return if enrolled.empty?

      past = @class_sessions.select { |r| (r.recordable.ends_at || r.recordable.starts_at) < @now }
      marked = Attendance.where(schedule_entry_id: past.map(&:recordable_id)).distinct.pluck(:schedule_entry_id)
      missing = past.reject { |r| marked.include?(r.recordable_id) }
      item("attendance", "attendance", count: missing.size, title: missing.last.title, date: day_of(missing.last)) if missing.any?
    end

    def program
      upcoming = @class_sessions.find { |r| r.recordable.starts_at >= @now }
      return if upcoming.nil? || upcoming.recordable.starts_at.to_date > @today + PROGRAM_LEAD

      from = upcoming.recordable.starts_at.to_date
      to = (upcoming.recordable.ends_at || upcoming.recordable.starts_at).to_date
      return if @activity.session_program_items.where(day: from..[ from, to ].max).exists?

      item("program", "program", title: upcoming.title, date: from.iso8601)
    end

    def day_of(recording) = recording.recordable.starts_at.to_date.iso8601

    # ── The tasks ─────────────────────────────────────────────────────────

    def tasks
      @tasks ||= Recording.active.where(bucket_id: @activity.id, recordable_type: "Todo")
                          .joins("JOIN todos t ON t.id = recordings.recordable_id")
                          .where(t: { completed: false }).where("t.due_on <= ?", @today + TASK_LEAD)
                          .where.not(parent_id: Recording.where(bucket_id: @activity.id, recordable_type: "Todo").select(:id))
                          .order(Arel.sql("t.due_on, recordings.id")).limit(TASKS_MAX)
                          .preload(recordable: :assignees)
                          .map { |r| task(r) }
    end

    def task(recording)
      todo = recording.recordable
      item("task", nil, late: todo.due_on < @today, title: recording.title, date: todo.due_on.iso8601,
                        people: todo.assignees.map(&:display_name), url: LinkV2.app_url_path(recording) || ReactLinks.session(@header.list.id, "tasks"))
    end
  end
end
