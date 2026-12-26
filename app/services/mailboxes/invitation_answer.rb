module Mailboxes
  # « Oui », « Peut-être » or « Non » to an invitation: the email every calendar
  # understands (iTIP REPLY, RFC 5546), sent from the mailbox to the organizer.
  # Answering again replaces what was said.
  class InvitationAnswer
    PARTSTATS = { "accepted" => "ACCEPTED", "tentative" => "TENTATIVE", "declined" => "DECLINED" }.freeze

    def initialize(invitation, answer, by:)
      @invitation = invitation
      @answer = answer
      @author = by
      @mailbox = invitation.mailbox
    end

    def call
      sent = @mailbox.gmail.send_message(email.encoded, thread_id: @invitation.conversation&.gmail_thread_id)
      @invitation.update!(answer: @answer, answered_by: @author, answered_at: Time.current)
      file(sent)
    end

    private

    # It has left: whatever happens now, the minute sync sees to it.
    def file(sent)
      conversation = ThreadSync.new(@mailbox).call(sent["threadId"]) or return

      conversation.messages.where(gmail_id: sent["id"]).update_all(author_id: @author.id)
      conversation.update!(assignee: @author) if conversation.assignee.nil? && !conversation.personal?
      conversation.read_by!(@author)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { source: "Mailboxes::InvitationAnswer", invitation: @invitation.id })
    end

    def email
      message = @invitation.mail_message
      words, reply = text, calendar
      ::Mail.new(charset: "UTF-8").tap do |mail|
        mail.from = address(@author.full_name, @mailbox.email_address)
        mail.to = address(@invitation.organizer_name, @invitation.organizer_email)
        mail.subject = "#{I18n.t("mail_invitations.subjects.#{@answer}", locale: :fr)} : #{title}"
        if message&.message_id_header
          mail.in_reply_to = message.message_id_header
          mail.references = [ *message.references_header.to_s.split, message.message_id_header ].uniq.last(30).join(" ")
        end
        mail.content_type = "multipart/alternative"
        mail.add_part(::Mail::Part.new { content_type "text/plain; charset=UTF-8"; body words })
        mail.add_part(::Mail::Part.new { content_type "text/calendar; charset=UTF-8; method=REPLY"; body reply })
      end
    end

    def address(name, email) = ::Mail::Address.new(email).tap { |a| a.display_name = OutgoingEmail.clean_name(name) if name.present? }.format

    def title = @invitation.title.presence || I18n.t("mail_invitations.untitled", locale: :fr)

    def text
      day = I18n.l(@invitation.starts_at.to_date, format: :long, locale: :fr)
      moment = @invitation.all_day ? day : "#{day} à #{@invitation.starts_at.strftime("%H:%M")}"
      I18n.t("mail_invitations.answers.#{@answer}", locale: :fr, name: @author.full_name, title: title, date: moment)
    end

    def calendar
      i = @invitation
      me = ::Icalendar::Values::CalAddress.new("mailto:#{i.attendee_email || @mailbox.email_address}", "partstat" => PARTSTATS.fetch(@answer), "cn" => @author.full_name)
      host = ::Icalendar::Values::CalAddress.new("mailto:#{i.organizer_email}", { "cn" => i.organizer_name }.compact)
      ::Icalendar::Calendar.new.tap do |file|
        file.prodid = "-//Semisto//My Semisto//FR"
        file.append_custom_property("METHOD", "REPLY")
        file.event do |event|
          event.uid = i.uid
          event.sequence = i.sequence
          event.dtstamp = utc(Time.current)
          event.dtstart = day_or_time(i.starts_at)
          event.dtend = day_or_time(i.ends_at)
          event.recurrence_id = i.all_day ? day(Time.zone.parse(i.recurrence_id)) : utc(Time.zone.parse(i.recurrence_id)) if i.recurrence_id.present?
          event.summary = i.title if i.title
          event.organizer = host
          event.append_attendee(me)
        end
      end.to_ical
    end

    def day_or_time(time) = @invitation.all_day ? day(time) : utc(time)
    def day(time) = ::Icalendar::Values::Date.new(time.in_time_zone(@invitation.time_zone).to_date)
    def utc(time) = ::Icalendar::Values::DateTime.new(time.utc.strftime("%Y%m%dT%H%M%SZ"), "tzid" => "UTC")
  end
end
