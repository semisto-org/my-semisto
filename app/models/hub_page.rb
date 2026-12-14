# v2 (#376): the hub page (« Page du hub » of the v2 mockup canvas): the
# latest monthly news, what is coming up at the hub, the newcomers and, at the
# bottom, the hub's admins. A read, nothing is stored.
#
# No reading rule is rewritten here, each block borrows the one of the screen
# it leads to:
#   · news: `MySemisto::NouvellesDuMois` restricted to this hub, the very rule
#     of `GET /my/news/:id`, so « Lire les nouvelles » never meets a 404;
#   · upcoming: `AgendaPersonnel#prochains_du`, what the Agenda shows of this
#     hub to the same person (private projects stay out);
#   · newcomers: the member directory (`AnnuaireMembres`): only people who
#     opted in (`visible_in_directory`), only for a viewer the directory lets
#     in, with their commune and never their address. « New » is the window of
#     the member home (`MySemisto::Home::NEWCOMERS_WINDOW`), counted on the
#     enrollment in THIS hub;
#   · admins: the hub's `admin` memberships, human accounts only.
# An empty block is nil: the screen does not draw it.
class HubPage
  include MySemistoHelper

  UPCOMING = 4
  NEWCOMERS = 3
  LEAD_LENGTH = 220

  attr_reader :user, :hub

  def initialize(user, hub, impersonation: false, today: Date.current)
    @user = user
    @hub = hub
    @impersonation = impersonation
    @today = today
  end

  def as_json(*)
    { id: hub.id, name: hub.name, news: news, upcoming: upcoming.presence, newcomers: newcomers.presence, admins: admins.presence }
  end

  private

  def member = @member ||= MemberActor.of(user)

  def news
    recording = member && MySemisto::NouvellesDuMois.new(member).derniere_du(hub)
    return nil unless recording

    published_on = recording.created_at.to_date
    {
      id: recording.id,
      title: recording.title,
      published_on: published_on.iso8601,
      month: I18n.l(published_on, format: "%B"),
      lead: recording.recordable.body.to_plain_text.squish.truncate(LEAD_LENGTH, separator: " ").presence
    }
  end

  def upcoming
    AgendaPersonnel.new(user, debut: @today, fin: @today).prochains_du(hub, UPCOMING).map do |e|
      e.slice(:id, :title, :starts_at, :all_day, :pole, :openable, :website_url)
    end
  end

  def newcomers
    directory = AnnuaireMembres.new(user, impersonation: @impersonation)
    return [] if directory.introuvable? || !directory.autorise?

    joined = "COALESCE(member_enrollments.joined_on, member_enrollments.created_at::date)"
    AnnuaireMembres.scope
                   .joins(:member_enrollments)
                   .where(member_enrollments: { hub_id: hub.id, left_on: nil })
                   .where("#{joined} >= ?", @today - MySemisto::Home::NEWCOMERS_WINDOW)
                   .where.not(id: directory.member.id)
                   .group("members.id")
                   .reorder(Arel.sql("MAX(#{joined}) DESC"), "members.id DESC")
                   .limit(NEWCOMERS)
                   .map do |m|
                     { id: m.id, name: m.name, role: I18n.t("hub_page.newcomer_role"), commune: my_semisto_commune(m.city) }
                   end
  end

  def admins
    User.where(id: hub.memberships.where(role: "admin").select(:user_id), kind: "human").par_nom.map do |u|
      { id: u.id, name: u.display_name, me: u.id == user.id }
    end
  end

  # The v1 helpers speak `t` like a view.
  def t(...) = I18n.t(...)
end
