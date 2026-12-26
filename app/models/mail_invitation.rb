# A meeting one of our mailboxes is invited to (2026-12-26), as the latest email
# about it says, and what was answered. Accepted, it stands in the agenda of those
# who open the mailbox (`MailAgenda`), never among the events of the hub.
class MailInvitation < ApplicationRecord
  ANSWERS = %w[accepted tentative declined].freeze

  belongs_to :mailbox
  belongs_to :mail_message, optional: true
  belongs_to :answered_by, class_name: "User", optional: true

  validates :uid, presence: true
  validates :answer, inclusion: { in: ANSWERS }, allow_nil: true

  scope :in_agenda, -> { where(cancelled: false, answer: %w[accepted tentative]) }

  # What an email says of its meetings. An older email read later changes nothing.
  def self.record!(message, meetings)
    meetings.each do |meeting|
      row = find_or_initialize_by(mailbox_id: message.mailbox_id, uid: meeting.uid, recurrence_id: meeting.recurrence_id)
      row.take_in!(message, meeting) unless row.newer_than?(meeting)
    end
  end

  # The conversation has changed mailbox, its invitations go with it.
  def self.follow!(messages, mailbox)
    where(mail_message: messages).where.not(mailbox: mailbox).find_each do |row|
      twin = find_by(mailbox: mailbox, uid: row.uid, recurrence_id: row.recurrence_id)
      if twin&.answer then row.destroy!
      else
        twin&.destroy!
        row.update!(mailbox: mailbox)
      end
    end
  end

  def newer_than?(meeting)
    persisted? && [ sequence, stamped_at.to_i ].then { |mine| (mine <=> [ meeting.sequence, meeting.stamped_at.to_i ]) == 1 }
  end

  # The organizer's file knows what was answered elsewhere, in Gmail for instance.
  # At another hour, what was answered here no longer holds.
  def take_in!(message, meeting)
    assign_attributes(meeting.to_h.except(:attendees, :uid, :recurrence_id))
    known = PARTSTATS[meeting.attendees[mailbox.email_address]]
    self.answer = known || (answer unless persisted? && (changed & %w[starts_at ends_at rrule]).any?)
    assign_attributes(answered_by: nil, answered_at: nil) if answer_changed?
    update!(mail_message: message, attendee_email: meeting.attendees.key?(mailbox.email_address) ? mailbox.email_address : attendee_email)
  end

  PARTSTATS = { "ACCEPTED" => "accepted", "TENTATIVE" => "tentative", "DECLINED" => "declined" }.freeze
  private_constant :PARTSTATS

  # The organizer waits for an answer, and it can leave from here.
  def answerable?
    !cancelled && !over? && organizer_email.present? && !organizer_email.in?(mailbox.sister_addresses) && mailbox.active? && !conversation&.moving?
  end

  def conversation = mail_message&.mail_conversation
  def series? = rrule.present?
  def over? = next_date.last < Time.current

  # [starts_at, ends_at] of the meeting, or of the date of the series that comes next.
  def next_date
    @next_date ||= (series? && ends_at < Time.current && dates(Time.current..1.year.from_now, most: 1).first) || [ starts_at, ends_at ]
  end

  # As an agenda says it: whole days end on their last one, not on the day after.
  def last_moment(from, to) = all_day ? [ from, to - 1.day ].max : to

  # Its dates that touch a period, those of a series as many as there are.
  def dates(period, except: [], most: 100)
    return [ [ starts_at, ends_at ] ].select { |from, to| from <= period.last && to >= period.first } unless series?

    schedule.occurrences_between(period.first - (ends_at - starts_at), period.last).lazy.map { |o| o.start_time.in_time_zone }
            .reject { |from| from.in?(excluded_dates) || Mailboxes::CalendarFile.moment(from).in?(except) }
            .map { |from| [ from, from + (ends_at - starts_at) ] }.select { |_, to| to >= period.first }.first(most)
  # A rule nobody can follow: its first date stands.
  rescue ArgumentError, IceCube::UntilExceeded
    [ [ starts_at, ends_at ] ].select { |from, to| from <= period.last && to >= period.first }
  end

  # The event of the hub it is about, when it comes from our own agenda.
  def hub_event
    @hub_event ||= self.class.hub_events([ self ])[self]
  end

  # { invitation => recording }: what our agenda has already sent to Google.
  def self.hub_events(invitations)
    ids = invitations.index_with { |i| i.uid[/\A(.+)@google\.com\z/, 1] }.compact
    entries = ScheduleEntry.where(google_event_id: ids.values).index_by(&:google_event_id)
    records = Recording.active.where(recordable_type: "ScheduleEntry", recordable_id: entries.values.map(&:id)).index_by(&:recordable_id)
    ids.transform_values { |id| records[entries[id]&.id] }.compact
  end

  # « Chaque semaine »: { freq:, interval: }, or nil.
  def repeats = rrule && { freq: rrule[/FREQ=(\w+)/i, 1].downcase, interval: [ rrule[/INTERVAL=(\d+)/i, 1].to_i, 1 ].max }

  private

  def schedule
    IceCube::Schedule.new(starts_at.in_time_zone(time_zone)).tap { |s| s.add_recurrence_rule(IceCube::Rule.from_ical(rrule)) }
  end
end
