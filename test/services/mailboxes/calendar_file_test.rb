require "test_helper"
require_relative "../../support/invitation_file"

class Mailboxes::CalendarFileTest < ActiveSupport::TestCase
  test "an invitation says when, where, who invites and what it knows of the answers" do
    meeting = read(partstat: "ACCEPTED", more: [ "X-GOOGLE-CONFERENCE:https://meet.exemple.org/abc" ]).sole
    assert_equal [ "reunion-1@exemple.org", "", "Visite du jardin", "École du Vieux Tilleul" ], [ meeting.uid, meeting.recurrence_id, meeting.title, meeting.location ]
    assert_equal [ Time.utc(2027, 1, 5, 13), Time.utc(2027, 1, 5, 14), false, "Europe/Brussels" ], [ meeting.starts_at, meeting.ends_at, meeting.all_day, meeting.time_zone ]
    assert_equal [ "Hélène Marchal", "helene@ecole.exemple.org", "https://meet.exemple.org/abc" ], [ meeting.organizer_name, meeting.organizer_email, meeting.video_url ]
    assert_equal({ "wallonie@exemple.org" => "ACCEPTED" }, meeting.attendees)
    assert_not meeting.cancelled
  end

  test "whole days, hours elsewhere, Outlook's names of zones, hours without a zone" do
    days = read(from: "20270105", to: "20270107").sole
    assert days.all_day
    assert_equal [ "2027-01-05T00:00:00+01:00", "2027-01-07T00:00:00+01:00" ], [ days.starts_at, days.ends_at ].map(&:iso8601)
    assert_equal Time.utc(2027, 1, 5, 13), read(zone: "Romance Standard Time").sole.starts_at
    assert_equal Time.utc(2027, 1, 5, 19), read(zone: "\"Eastern Standard Time\"").sole.starts_at
    assert_equal Time.utc(2027, 1, 5, 13), read_text(InvitationFile.text.gsub(";TZID=Europe/Brussels", "")).sole.starts_at
    assert_equal Time.utc(2027, 1, 5, 14), read_text(InvitationFile.text.gsub(/;TZID=Europe\/Brussels:(\w+)/, ":\\1Z")).sole.starts_at
  end

  test "a series keeps its rule and the dates left out; a rule that would never end is not followed" do
    weekly = read(more: [ "RRULE:FREQ=WEEKLY;BYDAY=TU", "EXDATE;TZID=Europe/Brussels:20270112T140000,20270119T140000" ]).sole
    assert_equal "FREQ=WEEKLY;BYDAY=TU", weekly.rrule
    assert_equal [ Time.utc(2027, 1, 12, 13), Time.utc(2027, 1, 19, 13) ], weekly.excluded_dates
    [ "FREQ=SECONDLY", "FREQ=DAILY;BYHOUR=1,2;BYSECOND=1" ].each { |rule| assert_nil read(more: [ "RRULE:#{rule}" ]).sole.rrule }
  end

  test "one date of a series is known by its hour, whatever the way it is written" do
    here = read(more: [ "RECURRENCE-ID;TZID=Europe/Brussels:20270112T140000" ]).sole
    there = read(more: [ "RECURRENCE-ID:20270112T130000Z" ]).sole
    assert_equal [ "20270112T130000Z" ] * 2, [ here.recurrence_id, there.recurrence_id ]
  end

  test "a cancellation says so; an answer, a ticket or nonsense invite to nothing" do
    assert read(kind: "CANCEL").sole.cancelled
    assert_empty read(kind: "REPLY")
    assert_empty read(kind: "PUBLISH")
    [ nil, "", "BEGIN:VCALENDAR\nBEGIN:VEVENT", "\xFF\xFE", "a" * 2.megabytes ].each { |text| assert_empty read_text(text) }
  end

  private

  def read(**facts) = read_text(InvitationFile.text(**facts))
  def read_text(text) = Mailboxes::CalendarFile.new(text).meetings
end
