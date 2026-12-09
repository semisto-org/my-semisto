# v2 : les missions des Food Forest Heroes dans l'Espace Membre, ce que rendent
# les écrans My Semisto `MySemisto::MissionsController#index` et `#show` (et
# leurs partiels `my_semisto/missions/_*`), en données pour l'écran React.
#
# Aucune règle n'est réécrite ici : les hubs lus (`Mission.hub_ids_for`), les
# admins (`CarnetTeamMember.admin_hub_ids`), la visibilité d'une mission
# (`member_visible?`, ou admin de son hub), la recherche et les filtres, « Pour
# toi » (`HeroProfile`), la quête (`WelcomeQuest`), le rendez-vous de la semaine
# (`HeroesWeek`, `HeroOfTheMonth`) et « Qui a semé » (`MissionContributions`)
# sont ceux de la v1. Les phrases sont ses clés i18n (`missions.*`).
#
# Les gestes portés en v2 sont ceux du membre : « Ça m'intéresse », le « +1 »
# d'une idée, proposer une idée, mon positionnement, mon parcours, la vie d'une
# mission (nouvelles, pause, « Je continue », relais, retrait d'un Hero,
# « Mission accomplie », mercis : `Api::V1::MyMissionLifeController`). Les
# autres (l'engagement, le parrainage, tout ce qui reste d'admin) restent dans
# le portail v1 (/my/missions/…), vers lequel mènent les liens.
class MissionsMembre
  include ActionView::Helpers::NumberHelper
  include MissionsHelper

  V1 = "/my/missions".freeze
  URLS = Rails.application.routes.url_helpers

  attr_reader :member

  def initialize(member, impersonation: false, today: Date.current)
    @member = member
    @impersonation = impersonation
    @today = today
  end

  def hub_ids = @hub_ids ||= Mission.hub_ids_for(member)
  def admin_hub_ids = @admin_hub_ids ||= CarnetTeamMember.admin_hub_ids(member) & hub_ids
  def admin? = admin_hub_ids.any?
  def admin_of?(mission) = admin_hub_ids.include?(mission.hub_id)
  def impersonation? = @impersonation

  # `MissionsController#set_mission` : une mission des hubs du membre, visible
  # des membres, ou de n'importe quel statut pour l'admin de son hub.
  def find(id)
    mission = Mission.where(hub_id: hub_ids).find_by(id: id.to_s[/\A\d+\z/])
    mission if mission && (mission.member_visible? || admin_of?(mission))
  end

  # ── La liste (`index`) ──────────────────────────────────────────────────
  def index(q: nil, category: nil)
    category = category.presence_in(Mission::CATEGORIES)
    q = q.is_a?(String) ? q.strip.first(100) : ""
    scope = Mission.where(hub_id: hub_ids).in_category(category).matching(q)
                   .includes(:interests, crest_attachment: :blob, photos: { image_attachment: :blob })
    missions = scope.publicly_visible.for_listing.to_a
    open = missions.select(&:open?)
    proposed = scope.where(status: "proposed").includes(:votes, :created_by).to_a
                    .sort_by { |m| [ -m.votes.size, -m.created_at.to_i ] }
    archived = admin? ? scope.where(status: "archived").for_listing.to_a : []
    profile = HeroProfile.new(member)
    filtered = category.present? || q.present?

    {
      admin: admin?,
      q: q,
      category: category,
      categories: Mission::CATEGORIES.map { { key: _1, label: t("missions.categories.#{_1}") } },
      links: links,
      quest: impersonation? ? nil : WelcomeQuest.new(member).summary(liens: { "profile" => "/app/member/profile", "interest" => "#missions-open" }),
      # « Pour toi » : sans recherche ni filtre, comme la v1.
      for_you: filtered ? nil : { complete: profile.complete?, missions: profile.for_you(open).map { card(_1) } },
      open: open.map { card(_1) },
      filled: missions.select(&:filled?).map { card(_1) },
      completed: missions.select(&:completed?).map { card(_1) },
      archived: archived.map { card(_1) },
      proposals: proposed.map { proposal_line(_1) },
      week: week
    }
  end

  # ── Une mission (`show`) ─────────────────────────────────────────────────
  def show(mission)
    admin = admin_of?(mission)
    assignment = mission.assignment_of(member)
    {
      id: mission.id,
      title: mission.title,
      admin: admin,
      hub_id: mission.hub_id,
      member_visible: mission.member_visible?,
      can_complete: admin && !impersonation? && (mission.open? || mission.filled?),
      status: status(mission),
      category: category(mission),
      first_step: mission.first_step?,
      v1_href: "#{V1}/#{mission.id}",
      accomplished: accomplished(mission),
      assignment: assignment && assignment_of(mission, assignment),
      photos: mission.photos.select { _1.image.attached? }.each_with_index.map { |photo, i| photo_of(photo, i) },
      description_html: html(mission.description),
      outcomes: mission.outcomes.map { { title: _1.title, achieved: _1.achieved? } },
      indicators: mission.indicators.map { indicator(_1) },
      updates: updates(mission, admin),
      details: {
        duration: mission_duration_label(mission),
        location: mission_location_label(mission),
        remote: mission.remote?,
        places: t("missions.places", count: mission.places),
        envelope: mission_envelope_label(mission)
      },
      referent: mission.referent && person(mission.referent).merge(href: "/my/directory/#{mission.referent_id}"),
      proposal: mission.proposal? ? proposal_card(mission, admin) : nil,
      crest_url: mission.crest.attached? ? representation(mission.crest.variant(resize_to_limit: [ 320, 320 ])) : nil,
      team: (admin && !mission.proposed?) || mission.assignments.any? ? team(mission, admin) : nil,
      sown: mission.project || (admin && !mission.proposed?) ? sown(mission, admin) : nil,
      interest: assignment || mission.proposed? ? nil : interest(mission)
    }
  end

  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)

  private

  def links
    {
      journey: "/app/member/missions/journey",
      propose: "/app/member/missions/propose",
      positioning: "/app/member/missions/positioning",
      welcome: admin? ? "#{V1}/welcome" : nil,
      new: admin? ? "#{V1}/new" : nil
    }
  end

  def status(mission) = { key: mission.status, label: t("missions.statuses.#{mission.status}") }
  def category(mission) = mission.category && { key: mission.category, label: t("missions.categories.#{mission.category}") }

  # `missions/_card` : la photo de couverture, l'écusson, le chantier, l'état.
  def card(mission)
    photo = mission.photos.detect { _1.image.attached? }
    {
      id: mission.id,
      title: mission.title,
      category: category(mission),
      status: status(mission),
      first_step: mission.first_step?,
      duration: mission_duration_label(mission),
      location: mission_location_label(mission),
      remote: mission.remote?,
      places: t("missions.places", count: mission.places),
      interested: mission.open? ? t("missions.interested", count: mission.interests.size) : nil,
      cover: photo && { url: representation(photo.image.variant(resize_to_fill: [ 640, 480 ])), alt: photo.caption.to_s },
      crest_url: mission.crest.attached? ? representation(mission.crest.variant(resize_to_limit: [ 112, 112 ])) : nil
    }
  end

  # `missions/_proposals` et `_vote_button` : on ne soutient pas sa propre idée.
  def proposal_line(mission)
    {
      id: mission.id,
      title: mission.title,
      by: t("missions.proposals.by", name: mission.created_by&.display_name || t("missions.updates.someone")),
      category: category(mission),
      vote: vote(mission)
    }
  end

  def vote(mission)
    own = mission.created_by_id == member.id
    count = mission.votes.size
    {
      count: count,
      label: t("missions.proposals.votes", count: count),
      voted: mission.voted_by?(member),
      can_vote: mission.proposed? && !own && !impersonation?
    }
  end

  # `missions/_proposal_card` : la note de décision pour l'admin et l'auteur.
  def proposal_card(mission, admin)
    {
      by: t("missions.proposals.by", name: mission.created_by&.display_name || t("missions.updates.someone")),
      vote: vote(mission),
      decision_note: mission.archived? && (admin || mission.created_by_id == member.id) ? mission.decision_note.presence : nil,
      can_decide: admin && mission.proposed?
    }
  end

  # `missions/_week` : le Hero du mois de chaque hub, le défi, le fil.
  def week
    heroes_week = HeroesWeek.new(hub_ids, on: @today)
    heroes = Hub.where(id: hub_ids).order(:name).map { HeroOfTheMonth.new(_1, on: @today) }
    {
      heroes_of_month: heroes.map do |hom|
        {
          hub_id: hom.hub.id,
          title: t("missions.together.hero_month_title", month: l(hom.month, format: "%B")) + (heroes.size > 1 ? " · #{hom.hub.name}" : ""),
          open: hom.open?,
          vote_call: hom.open? ? t("missions.together.vote_call", count: hom.candidates.size) : nil,
          vote_href: hom.open? && hom.candidates.any? ? "#{V1}/hero-du-mois?hub_id=#{hom.hub.id}" : nil,
          winners: hom.open? ? [] : hom.winners.map(&:display_name)
        }
      end,
      challenge: {
        title: t("missions.together.challenge_title", month: l(@today, format: "%B")),
        text: t("missions.together.challenge_text", hours: mission_number(heroes_week.hours_this_month), target: heroes_week.target),
        percent: heroes_week.percent
      },
      feed: heroes_week.items.map { feed_item(_1) }
    }
  end

  # `missions/_feed_line` : la phrase, coupée autour du titre de la mission
  # pour que l'écran en fasse un lien.
  COUPURE = "\u0000".freeze

  def feed_item(item)
    name = ->(m) { m ? (m.first_name.presence || m.display_name) : t("missions.updates.someone") }
    phrase = t("missions.together.feed.#{item.kind}_html", name: name.call(item.member), other: name.call(item.other), mission: COUPURE)
    before, after = ActionController::Base.helpers.strip_tags(phrase).split(COUPURE, 2)
    {
      kind: item.kind,
      before: CGI.unescapeHTML(before.to_s),
      mission: { id: item.mission.id, title: item.mission.title },
      after: CGI.unescapeHTML(after.to_s),
      quote: item.text.presence,
      date: l(item.at.to_date, format: :long)
    }
  end

  def accomplished(mission)
    return nil unless mission.completed?
    heroes = mission.assignments.select { _1.end_kind == "completed" }.map { _1.member.first_name.presence || _1.member.display_name }
    { title: t("missions.life.accomplished_title"), thanks: heroes.any? ? t("missions.life.accomplished_thanks", names: heroes.to_sentence) : nil }
  end

  # `missions/_hero_banner` : l'engagement à accepter, puis le kit. Les gestes
  # (accepter, souffler, continuer, passer le relais) restent en v1.
  def assignment_of(mission, assignment)
    {
      state: assignment.pending? ? "pending" : "active",
      engagement_href: "#{V1}/#{mission.id}/engagement",
      manage_href: "#{V1}/#{mission.id}#kit",
      welcome: t("missions.kit.welcome", name: member.first_name.presence || member.display_name),
      project: mission.project && { name: mission.project.name, href: "/ouvrir/projet/#{mission.project_id}" },
      referent: mission.referent ? t("missions.kit.referent", name: mission.referent.display_name) : t("missions.kit.no_referent"),
      mentor: assignment.mentor ? t("missions.together.kit_mentor", name: assignment.mentor.display_name) : nil,
      renewal_due: assignment.active? && assignment.renewal_due?,
      active: assignment.active?,
      paused: assignment.paused?,
      can_act: !impersonation?,
      pause_min: (@today + 1).iso8601,
      pause_max: (@today + MissionAssignment::MAX_PAUSE).iso8601,
      pause_default: (@today + 1.month).iso8601,
      paused_until: assignment.paused? ? t("missions.life.paused_until", date: l(assignment.paused_until, format: :long)) : nil
    }
  end

  def photo_of(photo, i)
    {
      url: representation(photo.image.variant(resize_to_limit: [ 1400, 1400 ])),
      caption: photo.caption.presence,
      alt: photo.caption.presence || t("missions.show.photo_alt", n: i + 1)
    }
  end

  def indicator(indicator)
    value = indicator.target ? t("missions.show.indicator_target", value: mission_number(indicator.value), target: mission_number(indicator.target)) : mission_number(indicator.value)
    { name: indicator.name, value: value, unit: indicator.unit.presence, percent: indicator.percent }
  end

  # `missions/_updates` : lues ici ; on les écrit et on les retire en v1.
  def updates(mission, admin)
    items = mission.updates.includes(:rich_text_body, :author, photo_attachment: :blob).to_a
    can_post = mission.can_post_update?(member, admin: admin) && !mission.completed? && !mission.archived?
    {
      can_post: can_post,
      post_href: "#{V1}/#{mission.id}#nouvelles",
      can_act: !impersonation?,
      prompt: t(mission.updated_this_month?(@today) ? "missions.updates.prompt_more" : "missions.updates.prompt", month: l(@today, format: "%B")),
      photo_types: MissionUpdate::PHOTO_TYPES,
      photo_max_bytes: MissionUpdate::MAX_PHOTO,
      items: items.map do |u|
        {
          id: u.id,
          can_delete: !impersonation? && (u.author_id == member.id || admin),
          author: u.author ? person(u.author) : { name: t("missions.updates.someone"), initials: "?", avatar_url: nil },
          date: l(u.created_at.to_date, format: :long),
          body_html: html(u.body),
          photo_url: u.photo.attached? ? representation(u.photo.variant(resize_to_limit: [ 1200, 1200 ])) : nil
        }
      end
    }
  end

  # `missions/_team` : en public, un retrait se dit comme un relais ; son motif
  # ne se lit que par les admins, le mot de relais par l'équipe de la mission.
  def team(mission, admin)
    live = mission.assignments.select(&:live?)
    past = mission.assignments.select(&:ended?)
    inner = admin || mission.hero?(member) || mission.referent?(member)
    {
      places: t("missions.team.places", taken: live.size, places: mission.places),
      manage_href: admin ? "#{V1}/#{mission.id}#equipe" : nil,
      heroes: live.map do |a|
        status = if a.paused? then t("missions.life.team_paused", date: l(a.paused_until, format: :long))
        elsif a.active? then t("missions.team.hero_since", date: l(a.started_on, format: :long))
        else t("missions.team.awaiting_engagement")
        end
        person(a.member).merge(
          assignment_id: a.id,
          can_thank: a.active? && a.member_id != member.id && !impersonation?,
          can_remove: admin && a.active? && !impersonation?,
          active: a.active?,
          status: status,
          mentor: a.mentor ? t("missions.together.mentored_by", name: a.mentor.display_name) : nil,
          thank_href: a.active? && a.member_id != member.id && !impersonation? ? "#{V1}/#{mission.id}#equipe" : nil,
          thank_label: t("missions.together.thank", name: a.member.first_name.presence || a.member.display_name)
        )
      end,
      thanks_count: mission.thanks.size,
      thanks: mission.thanks.includes(:from_member, :to_member).first(5).map do |thx|
        {
          line: t("missions.together.thanks_line", from: thx.from_member.first_name.presence || thx.from_member.display_name,
                                                   to: thx.to_member.first_name.presence || thx.to_member.display_name),
          note: thx.note.presence
        }
      end,
      past: past.map do |a|
        {
          name: a.member.display_name,
          line: a.end_kind == "completed" ? t("missions.life.past_completed") : t("missions.life.past_handover"),
          removal_reason: admin && a.end_kind == "removed" && a.end_reason.present? ? t("missions.life.removal_reason", reason: a.end_reason) : nil,
          handover_note: inner ? a.handover_note.presence : nil
        }
      end
    }
  end

  # `missions/_sown` : le total et les prénoms pour tous ; le détail de chacun
  # pour l'admin, sa propre ligne pour le membre. Revoir les heures et régler
  # l'enveloppe restent en v1.
  def sown(mission, admin)
    contributions = mission.contributions
    rows = if contributions.any?
      admin ? contributions.rows : [ contributions.row_for(member) ].compact
    else
      []
    end
    envelope = if mission.hours_envelope
      used = contributions.hours_in_period
      {
        text: t(mission.role? ? "missions.hours.envelope_month" : "missions.hours.envelope_total", used: mission_number(used), envelope: mission_number(mission.hours_envelope)),
        percent: [ (used / mission.hours_envelope * 100).round, 100 ].min,
        over: used > mission.hours_envelope
      }
    end
    names = contributions.any? ? contributions.public_rows.map(&:first_name).compact : []
    {
      any: contributions.any?,
      empty_text: contributions.any? ? nil : t(mission.project ? "missions.hours.none_yet" : "missions.hours.no_project"),
      total_hours: contributions.any? ? "#{mission_number(contributions.total_hours)} h" : nil,
      total_semos: contributions.any? ? Semos.amount(contributions.total_semos_cents) : nil,
      sowers: names.any? ? t("missions.hours.sowers", names: names.to_sentence) : nil,
      detail_caption: rows.any? ? t(admin ? "missions.hours.detail_admin" : "missions.hours.detail_self") : nil,
      detail: rows.map do |row|
        {
          name: row.member&.display_name,
          hours: "#{mission_number(row.hours)} h",
          semos: Semos.amount(row.semos_cents),
          dates: row.first_on == row.last_on ? l(row.first_on, format: :short) : "#{l(row.first_on, format: :short)} → #{l(row.last_on, format: :short)}"
        }
      end,
      envelope: envelope,
      review_href: admin || mission.referent?(member) ? "#{V1}/#{mission.id}#heures" : nil
    }
  end

  # `missions/_interest` : lever la main avec un petit mot, publié sur la mission.
  def interest(mission)
    mine = mission.interest_of(member)
    {
      open: mission.open?,
      can_act: !impersonation?,
      mine: mine && { note: mine.note.to_s },
      items: mission.interests.includes(member: { avatar_image_attachment: :blob }).map do |i|
        person(i.member).merge(note: i.note.presence)
      end
    }
  end

  def person(m)
    {
      id: m.id,
      name: m.display_name,
      initials: my_semisto_initials(m),
      avatar_url: m.avatar_image.attached? ? URLS.rails_blob_path(m.avatar_image, only_path: true) : nil
    }
  end

  def my_semisto_initials(member)
    parts = member&.name.to_s.split(/[\s.@]+/).reject(&:blank?)
    (parts.first(2).map { |p| p[0] }.join.presence || member&.email.to_s[0] || "?").upcase
  end

  def representation(variant) = URLS.rails_representation_path(variant, only_path: true)

  def html(rich) = ActionController::Base.helpers.sanitize(rich&.body&.to_html.to_s)
end
