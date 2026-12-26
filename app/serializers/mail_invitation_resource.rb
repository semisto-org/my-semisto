# An invitation under the email that carries it. `event_url`: the event of our own
# agenda it is about.
class MailInvitationResource
  def initialize(invitation)
    @invitation = invitation
  end

  def as_json(*)
    i = @invitation
    starts_at, ends_at = i.next_date
    {
      id: i.id, title: i.title, location: i.location, video_url: i.video_url, starts_at: starts_at.iso8601, ends_at: i.last_moment(starts_at, ends_at).iso8601, all_day: i.all_day,
      repeats: i.repeats, cancelled: i.cancelled, past: i.over?, organizer: { name: i.organizer_name, email: i.organizer_email },
      answer: i.answer, answered_by: i.answered_by && MailSpace.person(i.answered_by), answerable: i.answerable?,
      event_url: i.hub_event && "/ouvrir/recording/#{i.hub_event.id}"
    }
  end
end
