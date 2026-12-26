# The calendar file of an invitation, as Google and Outlook write it.
module InvitationFile
  module_function

  def text(uid: "reunion-1@exemple.org", kind: "REQUEST", from: "20270105T140000", to: "20270105T150000", zone: "Europe/Brussels", title: "Visite du jardin",
           sequence: 0, stamp: "20261226T090000Z", partstat: "NEEDS-ACTION", guest: "wallonie@exemple.org", host: "helene@ecole.exemple.org", more: [])
    stamped = from.length == 8 ? ";VALUE=DATE" : ";TZID=#{zone}"
    [
      "BEGIN:VCALENDAR", "PRODID:-//Exemple//FR", "VERSION:2.0", "METHOD:#{kind}", "BEGIN:VEVENT", "UID:#{uid}", "SEQUENCE:#{sequence}", "DTSTAMP:#{stamp}",
      "DTSTART#{stamped}:#{from}", "DTEND#{stamped}:#{to}", "ORGANIZER;CN=Hélène Marchal:mailto:#{host}",
      "ATTENDEE;CUTYPE=INDIVIDUAL;PARTSTAT=#{partstat};RSVP=TRUE;CN=Semisto:mailto:#{guest}", "SUMMARY:#{title}", "LOCATION:École du Vieux Tilleul", *more, "END:VEVENT", "END:VCALENDAR"
    ].join("\r\n") + "\r\n"
  end
end
