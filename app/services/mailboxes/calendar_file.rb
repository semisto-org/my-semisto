module Mailboxes
  # The meetings an iCalendar file invites to, moves or cancels (RFC 5545, 5546).
  # An answer to one of ours, or an event merely handed over (a ticket), is not an
  # invitation: `meetings` is then empty.
  class CalendarFile
    Meeting = Data.define(:uid, :recurrence_id, :sequence, :stamped_at, :cancelled, :title, :location, :video_url, :organizer_name, :organizer_email,
                          :attendees, :starts_at, :ends_at, :all_day, :time_zone, :rrule, :excluded_dates)

    MAX = 1.megabyte
    INVITES = %w[REQUEST CANCEL].freeze
    # Several times an hour is no meeting, and would take forever to unfold.
    RULE = /\AFREQ=(DAILY|WEEKLY|MONTHLY|YEARLY)\b(?!.*BY(?:HOUR|MINUTE|SECOND)=)/i
    YEARS = 2000..2100
    # Outlook names its time zones its own way.
    OUTLOOK_ZONES = {
      "Romance Standard Time" => "Europe/Brussels", "W. Europe Standard Time" => "Europe/Berlin", "Central Europe Standard Time" => "Europe/Budapest",
      "Central European Standard Time" => "Europe/Warsaw", "GMT Standard Time" => "Europe/London", "Greenwich Standard Time" => "Africa/Abidjan",
      "E. Europe Standard Time" => "Europe/Chisinau", "GTB Standard Time" => "Europe/Bucharest", "FLE Standard Time" => "Europe/Kyiv",
      "Eastern Standard Time" => "America/New_York", "Central Standard Time" => "America/Chicago", "Mountain Standard Time" => "America/Denver",
      "Pacific Standard Time" => "America/Los_Angeles", "Morocco Standard Time" => "Africa/Casablanca"
    }.freeze
    VIDEO = %w[x_google_conference x_microsoft_skypeteamsmeetingurl].freeze

    # `kind`: the METHOD the email itself announces, for a file that does not say it.
    def initialize(text, kind: nil)
      @text = text.to_s
      @kind = kind
    end

    def meetings
      return [] if @text.blank? || @text.bytesize > MAX

      ::Icalendar::Calendar.parse(@text).flat_map do |calendar|
        method = (calendar.ip_method.presence || @kind).to_s.upcase
        INVITES.include?(method) ? calendar.events.filter_map { |event| meeting(event, method) } : []
      end
    # Whatever a stranger's program wrote, the email itself is always received.
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { source: "Mailboxes::CalendarFile" })
      []
    end

    private

    def meeting(event, method)
      uid = text(event.uid, 1000)
      zone = zone_of(event.dtstart)
      starts_at = time(event.dtstart, zone)
      return nil if uid.nil? || starts_at.nil? || !YEARS.cover?(starts_at.year)

      all_day = date?(event.dtstart)
      Meeting.new(
        uid: uid, recurrence_id: self.class.moment(event.recurrence_id && time(event.recurrence_id, zone)), sequence: event.sequence.to_i.clamp(0, 2**31 - 1),
        stamped_at: time(event.dtstamp, zone), cancelled: method == "CANCEL" || event.status.to_s.casecmp?("CANCELLED"),
        title: text(event.summary, 500), location: text(event.location, 1000), video_url: video(event),
        organizer_name: text(parameter(event.organizer, "cn"), 255), organizer_email: address(event.organizer),
        attendees: Array(event.attendee).filter_map { |a| address(a)&.then { |email| [ email, parameter(a, "partstat").to_s.upcase ] } }.to_h,
        starts_at: starts_at, ends_at: [ ending(event, starts_at, zone, all_day), starts_at ].max, all_day: all_day, time_zone: zone.name,
        rrule: event.rrule.first&.value_ical&.then { |rule| rule if rule.length <= 500 && rule.match?(RULE) },
        excluded_dates: Array(event.exdate).flatten.first(500).filter_map { |date| time(date, zone) }
      )
    end

    # One date of a series, written the same way whatever the program.
    def self.moment(time) = time ? time.utc.strftime("%Y%m%dT%H%M%SZ") : ""

    def ending(event, starts_at, zone, all_day)
      return time(event.dtend, zone) || starts_at if event.dtend

      length = event.duration
      return all_day ? starts_at + 1.day : starts_at if length.nil?

      starts_at + length.weeks.weeks + length.days.days + length.hours.hours + length.minutes.minutes + length.seconds.seconds
    end

    def date?(value) = value.is_a?(::Icalendar::Values::Date)

    # What the clock says there, in the zone it is written in.
    def time(value, zone)
      return nil if value.nil?
      return zone.local(value.year, value.month, value.day) if date?(value)
      return value.to_time.in_time_zone(zone) if value.tz_utc || (tzid(value) && !known_zone(tzid(value)))

      (known_zone(tzid(value)) || zone).local(value.year, value.month, value.day, value.hour, value.min, value.sec)
    end

    def zone_of(value) = known_zone(tzid(value)) || Time.zone
    def known_zone(name) = name && Time.find_zone(OUTLOOK_ZONES.fetch(name, name))
    def tzid(value) = value && parameter(value, "tzid")&.delete("\"")

    def parameter(value, name) = Array(value.respond_to?(:ical_params) ? value.ical_params[name] : nil).first

    def address(value) = value.to_s[/\Amailto:(.+@.+)\z/i, 1]&.strip&.downcase&.first(255)

    def video(event)
      VIDEO.flat_map { |name| event.custom_property(name) }.map(&:to_s).push(*event.location.to_s.scan(%r{https://[^\s<>"]+})).find { |url| UrlWeb.sure(url) && url.length <= 1000 }
    end

    def text(value, max) = value.to_s.scrub("").delete("\u0000").squish.presence&.truncate(max)
  end
end
