# Shared helpers for hub life on Accueil (`HomePage::Personal`): newcomers of
# one hub as the member directory shows them, and the upcoming window size.
# The per-hub page (`GET /my/hubs/:id/page`) is gone — `/` is the only door.
class HubPage
  include MySemistoHelper

  UPCOMING = 4
  NEWCOMERS = 3

  # The newcomers of one hub as the member directory shows them (Accueil
  # `welcome`): nobody for a viewer the directory refuses, only people who
  # opted in, never the viewer. `actor` is a User (team) or a Member (portal).
  def self.newcomer_members(actor, hub, impersonation: false, today: Date.current, limit: NEWCOMERS)
    directory = MemberDirectory.new(actor, impersonation: impersonation)
    return [] if directory.missing_record? || !directory.allowed_member?

    joined = "COALESCE(member_enrollments.joined_on, member_enrollments.created_at::date)"
    MemberDirectory.scope
                   .joins(:member_enrollments)
                   .where(member_enrollments: { hub_id: hub.id, left_on: nil })
                   .where("#{joined} >= ?", today - MySemisto::Home::NEWCOMERS_WINDOW)
                   .where.not(id: directory.member.id)
                   .group("members.id")
                   .reorder(Arel.sql("MAX(#{joined}) DESC"), "members.id DESC")
                   .limit(limit)
                   .to_a
  end
end
