# v2 : « Mon parcours » d'un Food Forest Hero, ce que montre l'écran My Semisto
# `MySemisto::HeroJourneyController#show` (vue `hero_journey/show`) : le niveau
# et la frise des niveaux, ce qui manque pour le suivant, le compteur des mois
# où l'on a semé, « Ma semaine » (intention privée et e-mail du lundi), les
# mercis reçus, les badges, les écussons et les missions vécues.
#
# Aucune règle n'est réécrite ici : niveaux, compteur et badges sont
# `HeroJourney`, les phrases sont les clés `missions.*` de la v1. Ouvrir la page
# inscrit les badges mérités (`award_due!`), comme la v1, sauf en prise
# d'identité. Page personnelle : rien n'en sort vers l'annuaire.
class HeroPathway
  URLS = Rails.application.routes.url_helpers

  attr_reader :member

  def initialize(member, impersonation: false)
    @member = member
    @impersonation = impersonation
    @journey = HeroJourney.new(member)
  end

  def register_badges! = (@journey.award_due! unless @impersonation)

  def as_json(*)
    {
      level: level,
      levels: levels,
      upcoming: upcoming,
      counter: {
        number: @journey.sown_months,
        label: I18n.t("missions.journey.sown_months", count: @journey.sown_months),
        help: I18n.t("missions.journey.counter_hint")
      },
      week: week,
      mercis: thanks_received,
      badges: badges,
      crests: crests,
      missions: missions,
      is_private: I18n.t("missions.journey.private")
    }
  end

  private

  def name(level) = I18n.t("missions.journey.levels.#{level.key}.name")

  def level
    level = @journey.level
    return { key: nil, name: I18n.t("missions.journey.not_yet"), text: I18n.t("missions.journey.not_yet_text") } unless level
    { key: level.key, name: name(level), text: I18n.t("missions.journey.levels.#{level.key}.text") }
  end

  def levels
    reached = @journey.level && HeroJourney::LEVELS.index(@journey.level)
    HeroJourney::LEVELS.each_with_index.map { |l, i| { key: l.key, name: name(l), reached: !reached.nil? && i <= reached } }
  end

  def upcoming
    following = @journey.next_level
    missing = @journey.missing_for_next
    return nil unless following && missing
    what = [ (I18n.t("missions.journey.months", count: missing[:months]) if missing[:months].positive?),
             (I18n.t("missions.journey.missions", count: missing[:missions]) if missing[:missions].positive?) ].compact.to_sentence
    I18n.t("missions.journey.next", level: name(following), what: what)
  end

  # L'intention de la semaine ne vaut que pour la semaine en cours (vue v1).
  def week
    current = member.week_intention_on && member.week_intention_on >= Date.current.beginning_of_week
    { intent: current ? member.week_intention : nil, monday_email: member.heroes_weekly_email? }
  end

  def thanks_received
    rows = member.thanks_received.includes(:from_member, :mission).order(created_at: :desc).limit(20).map do |thanks|
      { text: I18n.t("missions.together.my_thanks_line", from: thanks.from_member.display_name, mission: thanks.mission.title), note: thanks.note }
    end
    { total: member.thanks_received.count, rows: rows }
  end

  def badges
    won = member.member_badges.index_by(&:key)
    list = MemberBadge::KEYS.map do |key|
      badge = won[key]
      {
        key: key,
        name: I18n.t("missions.journey.badge_names.#{key}"),
        comment: I18n.t("missions.journey.badge_how.#{key}"),
        won: badge.present?,
        le: badge && I18n.t("missions.journey.earned_on", date: I18n.l(badge.awarded_at.to_date, format: :long))
      }
    end
    { won: won.size, total: MemberBadge::KEYS.size, list: list }
  end

  def lived = @lived ||= @journey.lived_assignments.sort_by(&:engagement_accepted_at).reverse

  # Étape 7 : les écussons des missions vécues, à collectionner.
  def crests
    Mission.where(id: lived.map(&:mission_id)).with_attached_crest.select { _1.crest.attached? }.map do |mission|
      { mission_id: mission.id, title: mission.title, alt: I18n.t("missions.crest.alt", title: mission.title),
        image: URLS.rails_representation_path(mission.crest.variant(resize_to_limit: [ 224, 224 ]), only_path: true) }
    end
  end

  def missions
    lived.map do |a|
      start = I18n.l(a.engagement_accepted_at.to_date, format: :long)
      period = a.ended? ? I18n.t("missions.journey.span", from: start, to: I18n.l(a.ended_at.to_date, format: :long)) : I18n.t("missions.journey.since", from: start)
      { id: a.mission_id, title: a.mission.title, period: period }
    end
  end
end
