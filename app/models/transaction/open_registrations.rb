# 2026-12-29 (Michael): one transfer sometimes settles several Academy
# registrations at once (a couple's duo and their daughter: 2 130 € for three
# seats). The proposal engine looks for ONE piece of the movement's amount, so it
# has nothing to say. The person picks the activity, then says which registrations
# the money pays.
#
# This lists the hub's activities that still have something to collect, each with
# its registrations and what they owe. People NAMED in the counterparty or the memo
# come first, and so do their activities: the screen checks them beforehand.
class Transaction::OpenRegistrations
  def initialize(hub, transaction)
    @hub = hub
    @text = Transaction::ProposalsList::TextItem.new([ transaction.counterpart, transaction.memo ].compact.join(" "))
  end

  # [{ id, name, starts_on, named_count, registrations: [...] }]
  def sessions
    by_session = participants.group_by(&:bucket)
    Project.preload_academy_session_bounds(by_session.keys)
    by_session.filter_map { |session, people| session_row(session, people) }
              .sort_by { |s| [ s[:named_count].positive? ? 0 : 1, -(s[:starts_on]&.jd || 0), -s[:id] ] }
  end

  private

  def participants
    Participant.joins(:recording)
               .where(recordings: { bucket_id: @hub.projects.where(kind: "academy").select(:id), status: "active" })
               .where.not(status: "cancelled")
               .includes(:payments, :participant_category, :registration_packs, :contact, recording: :bucket).to_a
  end

  def session_row(session, people)
    companions = people.select(&:covered_by_pack?).group_by(&:companion_of_participant_id)
    rows = people.filter_map { |person| registration_row(person, companions.fetch(person.id, [])) }
    return if rows.empty?

    { id: session.id, name: session.name, starts_on: session.academy_first_day,
      named_count: rows.count { _1[:named] },
      registrations: rows.sort_by { |r| [ r[:named] ? 0 : 1, I18n.transliterate(r[:name].to_s).downcase ] } }
  end

  def registration_row(person, companions)
    paid = person.payments.select(&:paid?).sum(&:amount_cents)
    due = person.expected_cents - paid
    return unless due.positive?

    names = [ person, *companions ].map { _1.contact&.civil_name.to_s }
    { participant_id: person.id, name: names.first.presence || "Sans nom",
      # The seats of a pack are paid by one person: say whose seats the balance covers.
      companions: names.drop(1).compact_blank,
      expected_cents: person.expected_cents, paid_cents: paid, due_cents: due,
      named: names.any? { @text.sharing?(Transaction::ProposalsList::TextItem.new(_1).words) },
      url: ::Administratio::ReactLinks.registration(person) }
  end
end
