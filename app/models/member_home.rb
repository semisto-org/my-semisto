# v2, #377: the member space home (`/member`), the « Membre » profile of the
# single home. The calm home of the v2 mockup replaced « l'accueil vivant »
# (scene, sky, jar, tickets) by owner decision (2026-12-14); the directory
# invitation and the thank-yous stay. Polls and the welcome quest left the home.
#
# Blocks, each nil (or empty) when it has nothing to show, never an empty card:
#   · the header: first name, today, « membre depuis » (the earliest association
#     enrollment, `MySemisto::Home#root`);
#   · news: the latest « Nouvelles du mois » of my hubs (`MySemisto::MonthlyNews`);
#   · activity: my next Academy activity where I am registered (a real
#     participation, never a trainer or granted access), its carpooling door and
#     its document count;
#   · semos: activate my wallet, or its balance, what I earned this month and why;
#   · notebooks: the two latest notebooks I can read (`Notebook.visible_to`),
#     association members only, as the Carnets screen;
#   · herbarium: my lived activities and their latest stamps;
#   · mercis: the thank-yous of the week, faces from the directory only.
#
# No rule is rewritten here: everything comes from the v1 objects. Nothing is written.
class MemberHome
  include MySemistoHelper

  NOTEBOOKS = 2
  STAMPS = 5
  LEAD_LENGTH = 240

  attr_reader :user, :member

  def initialize(user, now: Time.current, impersonation: false)
    @user = MemberActor.user_of(user)
    @impersonation = impersonation
    @member = MemberActor.of(user)
    @now = now
  end

  # No member record (AI account, team account without membership): nothing to show.
  def missing_record? = member.nil?

  def impersonation? = @impersonation

  def home
    @home ||= MySemisto::Home.new(member, activities: MySemisto::AccessibleActivities.for(member).participations, today: today, now: @now)
  end

  def as_json(*)
    {
      first_name: my_semisto_first_name(member),
      today: today.iso8601,
      member_since: home.root.since&.iso8601,
      # As v1 (`DashboardController#show`), an impersonation never sees the
      # directory invitation: it is the member's own gesture.
      directory_invitation: !impersonation? && member.directory_invite?,
      # `DashboardController#redirect_holder_home`: a garden holder who is not an
      # association member goes to their designs (except while impersonating).
      to_designs: !impersonation? && !member.asbl_member? && member.design_holder?,
      news: news,
      activity: activity,
      semos: semos,
      notebooks: notebooks,
      herbarium: herbarium,
      mercis: thanks_received
    }
  end

  private

  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)

  def today = @now.to_date

  # ── The hub card: the latest news of the month ───────────────────────────
  def news
    recording = MySemisto::MonthlyNews.for_record(member)
    return nil unless recording

    {
      id: recording.id,
      hub: recording.bucket.hub&.name,
      title: recording.title,
      author: recording.creator&.display_name,
      published_at: recording.created_at.iso8601,
      lead: recording.recordable.body.to_plain_text.squish.truncate(LEAD_LENGTH, separator: " ", omission: "…").presence,
      url: "/app/news/#{recording.id}"
    }
  end

  # ── Academy: the next activity I am registered to ────────────────────────
  def activity
    ticket = home.tickets.find { MySemisto::MemberParticipant.for(member, _1.activity)&.alive? }
    return nil unless ticket

    project = ticket.activity
    {
      id: project.id,
      name: project.name,
      dates: my_semisto_date_range(project.academy_first_day, project.academy_last_day),
      place: ticket.place,
      # The activity screen's own rule (`MemberActivityScreen#carpooling`): a
      # registered participant, while the activity is not past. An activity
      # marked done (#995) is past even before its last day.
      carpooling: my_semisto_activity_bucket(project, today) != :past,
      documents: MySemisto::ActivityDocuments.counts_for([ project.id ]).fetch(project.id, 0),
      url: "/app/member/activities/#{project.id}"
    }
  end

  # ── My Semos, in the three states of the v1 jar (`dashboard/_jar`) ───────
  #   nil: Semos are not open in any of my hubs (nothing to act on);
  #   activate: open, but my wallet is not (the charter opens it);
  #   wallet: my balance, this month's gain and its reason.
  def semos
    return nil unless Semos::Wallet.hub_for(member, on: today)

    wallet = SemosAccount.wallet_of(member)
    return { state: "activate" } unless wallet

    month = today.all_month
    gains = Semos::Wallet.statement(wallet).select { _1.amount_cents.positive? && month.cover?(_1.entry.occurred_on) }
    latest = gains.first # the statement reads newest first
    {
      state: "wallet",
      balance_cents: wallet.balance_cents,
      month_gain_cents: gains.sum(&:amount_cents),
      month_gain_reason: latest && [ latest.label, latest.detail.presence ].compact.join(" · ")
    }
  end

  # ── New notebooks: reserved to association members, as the Carnets screen ─
  def notebooks
    return [] unless impersonation? || member.asbl_member?

    Notebook.visible_to(member).recent_first.includes(:authors).with_attached_pdf.limit(NOTEBOOKS).map do |notebook|
      {
        id: notebook.id,
        title: notebook.title,
        authors: notebook.authors.any? ? t("carnets.by", names: notebook.author_names.to_sentence) : nil,
        cover: notebook.cover_available? ? "/my/notebooks/#{notebook.id}/cover" : nil,
        url: "/app/member/notebooks/#{notebook.id}"
      }
    end
  end

  # ── My herbarium: the lived activities and their latest stamps ───────────
  def herbarium
    herbarium = home.herbarium
    return nil if herbarium.collected.empty?

    {
      lived: herbarium.collected.size,
      stamps: herbarium.strip(collected_count: STAMPS, to_collect_count: 0).map { MemberHerbarium.buffer(_1, today: today) }
    }
  end

  # ── The thank-yous of the week ───────────────────────────────────────────
  def thanks_received
    home.thanks.map do |thanks|
      {
        de: face_of(thanks.from),
        # As v1, only the recipient's first name: they may not be in the
        # directory, so neither their full name nor their photo goes out.
        a: thanks.to.id == member.id ? nil : { first_name: my_semisto_first_name(thanks.to) },
        note: thanks.note,
        mission: { id: thanks.href_mission.id, title: thanks.href_mission.title, link: "/app/member/missions/#{thanks.href_mission.id}" }
      }
    end
  end

  # A face: name, first name, photo (the screen draws initials on the name's color).
  def face_of(m)
    {
      id: m.id,
      name: m.name,
      first_name: my_semisto_first_name(m),
      avatar_url: m.avatar_image.attached? ? Rails.application.routes.url_helpers.rails_blob_path(m.avatar_image, only_path: true) : nil,
      # The profile exists only for a directory member (v1 answers 404).
      link: m.visible_in_directory? ? "/app/member/directory/#{m.id}" : nil
    }
  end
end
