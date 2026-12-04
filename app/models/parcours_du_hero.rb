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
    atteint = @journey.level && HeroJourney::LEVELS.index(@journey.level)
    HeroJourney::LEVELS.each_with_index.map { |l, i| { cle: l.key, nom: nom(l), atteint: !atteint.nil? && i <= atteint } }
  end

  def prochain
    suivant = @journey.next_level
    manque = @journey.missing_for_next
    return nil unless suivant && manque
    quoi = [ (I18n.t("missions.journey.months", count: manque[:months]) if manque[:months].positive?),
             (I18n.t("missions.journey.missions", count: manque[:missions]) if manque[:missions].positive?) ].compact.to_sentence
    I18n.t("missions.journey.next", level: nom(suivant), what: quoi)
  end

  # L'intention de la semaine ne vaut que pour la semaine en cours (vue v1).
  def semaine
    courante = member.week_intention_on && member.week_intention_on >= Date.current.beginning_of_week
    { intention: courante ? member.week_intention : nil, email_du_lundi: member.heroes_weekly_email? }
  end

  def mercis
    lignes = member.thanks_received.includes(:from_member, :mission).order(created_at: :desc).limit(20).map do |merci|
      { texte: I18n.t("missions.together.my_thanks_line", from: merci.from_member.display_name, mission: merci.mission.title), note: merci.note }
    end
    { total: member.thanks_received.count, lignes: lignes }
  end

  def badges
    gagnes = member.member_badges.index_by(&:key)
    liste = MemberBadge::KEYS.map do |cle|
      badge = gagnes[cle]
      {
        cle: cle,
        nom: I18n.t("missions.journey.badge_names.#{cle}"),
        comment: I18n.t("missions.journey.badge_how.#{cle}"),
        gagne: badge.present?,
        le: badge && I18n.t("missions.journey.earned_on", date: I18n.l(badge.awarded_at.to_date, format: :long))
      }
    end
    { gagnes: gagnes.size, total: MemberBadge::KEYS.size, liste: liste }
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
      debut = I18n.l(a.engagement_accepted_at.to_date, format: :long)
      periode = a.ended? ? I18n.t("missions.journey.span", from: debut, to: I18n.l(a.ended_at.to_date, format: :long)) : I18n.t("missions.journey.since", from: debut)
      { id: a.mission_id, titre: a.mission.title, periode: periode }
    end
  end
end
