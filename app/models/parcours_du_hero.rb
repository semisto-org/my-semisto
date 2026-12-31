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
class ParcoursDuHero
  URLS = Rails.application.routes.url_helpers

  attr_reader :member

  def initialize(member, impersonation: false)
    @member = member
    @impersonation = impersonation
    @journey = HeroJourney.new(member)
  end

  def inscrire_badges! = (@journey.award_due! unless @impersonation)

  def as_json(*)
    {
      niveau: niveau,
      niveaux: niveaux,
      prochain: prochain,
      compteur: {
        nombre: @journey.sown_months,
        libelle: I18n.t("missions.journey.sown_months", count: @journey.sown_months),
        aide: I18n.t("missions.journey.counter_hint")
      },
      semaine: semaine,
      mercis: mercis,
      badges: badges,
      ecussons: ecussons,
      missions: missions,
      prive: I18n.t("missions.journey.private")
    }
  end

  private

  def nom(level) = I18n.t("missions.journey.levels.#{level.key}.name")

  def niveau
    level = @journey.level
    return { cle: nil, nom: I18n.t("missions.journey.not_yet"), texte: I18n.t("missions.journey.not_yet_text") } unless level
    { cle: level.key, nom: nom(level), texte: I18n.t("missions.journey.levels.#{level.key}.text") }
  end

  def niveaux
    reached = @journey.level && HeroJourney::LEVELS.index(@journey.level)
    HeroJourney::LEVELS.each_with_index.map { |l, i| { cle: l.key, nom: nom(l), atteint: !reached.nil? && i <= reached } }
  end

  def prochain
    following = @journey.next_level
    missing = @journey.missing_for_next
    return nil unless following && missing
    what = [ (I18n.t("missions.journey.months", count: missing[:months]) if missing[:months].positive?),
             (I18n.t("missions.journey.missions", count: missing[:missions]) if missing[:missions].positive?) ].compact.to_sentence
    I18n.t("missions.journey.next", level: nom(following), what: what)
  end

  # L'intention de la semaine ne vaut que pour la semaine en cours (vue v1).
  def semaine
    current = member.week_intention_on && member.week_intention_on >= Date.current.beginning_of_week
    { intention: current ? member.week_intention : nil, email_du_lundi: member.heroes_weekly_email? }
  end

  def mercis
    rows = member.thanks_received.includes(:from_member, :mission).order(created_at: :desc).limit(20).map do |thanks|
      { texte: I18n.t("missions.together.my_thanks_line", from: thanks.from_member.display_name, mission: thanks.mission.title), note: thanks.note }
    end
    { total: member.thanks_received.count, lignes: rows }
  end

  def badges
    won = member.member_badges.index_by(&:key)
    list = MemberBadge::KEYS.map do |key|
      badge = won[key]
      {
        cle: key,
        nom: I18n.t("missions.journey.badge_names.#{key}"),
        comment: I18n.t("missions.journey.badge_how.#{key}"),
        gagne: badge.present?,
        le: badge && I18n.t("missions.journey.earned_on", date: I18n.l(badge.awarded_at.to_date, format: :long))
      }
    end
    { gagnes: won.size, total: MemberBadge::KEYS.size, liste: list }
  end

  def vecues = @vecues ||= @journey.lived_assignments.sort_by(&:engagement_accepted_at).reverse

  # Étape 7 : les écussons des missions vécues, à collectionner.
  def ecussons
    Mission.where(id: vecues.map(&:mission_id)).with_attached_crest.select { _1.crest.attached? }.map do |mission|
      { mission_id: mission.id, titre: mission.title, alt: I18n.t("missions.crest.alt", title: mission.title),
        image: URLS.rails_representation_path(mission.crest.variant(resize_to_limit: [ 224, 224 ]), only_path: true) }
    end
  end

  def missions
    vecues.map do |a|
      start = I18n.l(a.engagement_accepted_at.to_date, format: :long)
      period = a.ended? ? I18n.t("missions.journey.span", from: start, to: I18n.l(a.ended_at.to_date, format: :long)) : I18n.t("missions.journey.since", from: start)
      { id: a.mission_id, titre: a.mission.title, periode: period }
    end
  end
end
