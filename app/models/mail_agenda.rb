# The meetings accepted from an email, as the agenda of one person shows them:
# those of the mailboxes this person opens, the shared ones and their own. They
# are read here, never copied among the events of the hub.
class MailAgenda
  # `hubs`: those whose mail may be read. `mine`: only what this person goes to.
  def initialize(user, hubs, query: nil, mine: false)
    @user = user
    @hubs = hubs.select { |hub| user.granted?("mail", hub: hub) }
    @query = query
    @mine = mine
  end

  # The dates that touch a period, the earliest first.
  def between(first, last, most: 100)
    period = first.beginning_of_day..last.end_of_day
    found = rows(period)
    ours = MailInvitation.hub_events(found)
    changed = replaced(found)
    # Two of our mailboxes may be invited to the same meeting.
    found.reject { |i| ours.key?(i) }.flat_map { |i| i.dates(period, except: changed.fetch([ i.mailbox_id, i.uid ], []), most: most).map { |from, to| [ i, from, to ] } }
         .uniq { |i, from, _| [ i.uid, from ] }.sort_by { |i, from, _| [ from, i.id ] }.first(most).map { |i, from, to| present(i, from, to) }
  end

  private

  def rows(period)
    return [] if @hubs.empty?

    boxes = @hubs.flat_map { |hub| MailSpace.new(user: @user, hub: hub, private: true).open_mailboxes.to_a }
    @boxes = boxes.index_by(&:id)
    found = MailInvitation.in_agenda.where(mailbox_id: @boxes.keys).where(starts_at: ..period.last)
    found = found.where("ends_at >= ? OR rrule IS NOT NULL", period.first)
    found = found.where(answered_by: @user).or(found.where(mailbox_id: boxes.select(&:personal?).map(&:id))) if @mine
    found = found.where("title ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%") if @query.present?
    found.includes(:mail_message).order(:id).to_a
  end

  # The dates of a series that have a life of their own: moved, cancelled or
  # answered otherwise.
  def replaced(found)
    series = found.select { |i| i.series? && i.recurrence_id.blank? }
    MailInvitation.where(mailbox_id: series.map(&:mailbox_id), uid: series.map(&:uid)).where.not(recurrence_id: "")
                  .pluck(:mailbox_id, :uid, :recurrence_id).group_by { |row| row.first(2) }.transform_values { |list| list.map(&:last) }
  end

  def present(invitation, from, to)
    i = invitation
    box = @boxes.fetch(i.mailbox_id)
    {
      id: i.id, title: i.title, starts_at: from.in_time_zone.iso8601, ends_at: i.last_moment(from, to).in_time_zone.iso8601, all_day: i.all_day, location: i.location, video_url: i.video_url,
      organizer: i.organizer_name || i.organizer_email, tentative: i.answer == "tentative", hub_id: box.hub_id, mailbox: box.name, personal: box.personal?,
      url: i.mail_message && "/ouvrir/mail/#{i.mail_message.mail_conversation_id}"
    }
  end
end
