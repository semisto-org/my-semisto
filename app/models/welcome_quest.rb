# 2026-11-04 — LA QUÊTE DU WELCOME DAY (Food Forest Heroes, étape 3).
# Trois pas faisables sur place, le jour même (avis de l'expert, validé par
# Michael le 2026-11-03), qui donnent le badge « Semeur » :
#   profile  — se présenter : quelques mots sur sa fiche (`bio`) ;
#   interest — lever la main pour une mission (« Ça m'intéresse ») ;
#   met      — rencontrer quelqu'un de l'équipe, coché par un admin.
# Le portefeuille Semos et la première heure viennent après, en suggestions.
class WelcomeQuest
  STEPS = %w[profile interest met].freeze
  BADGE = "semeur".freeze

  attr_reader :member

  def initialize(member)
    @member = member
  end

  def done?(step)
    case step
    when "profile" then member.bio_text.to_s.squish.length >= 10
    when "interest" then member.mission_interests.exists?
    when "met" then member.welcome_met_at.present?
    end
  end

  def done_count = STEPS.count { done?(_1) }
  def complete? = done_count == STEPS.size
  def badge = member.member_badges.find_by(key: BADGE)
  def started? = done_count.positive?

  # v2 : ce que montrent l'accueil de l'Espace Membre et la page des missions
  # (`missions/_quest`) : la quête en cours, ou gagnée depuis moins de quatorze
  # jours ; rien au-delà. `liens` mène chaque pas à faire vers son écran.
  def summary(liens:, now: Time.current)
    return nil unless member.asbl_member?
    return { etat: "gagnee" } if badge && badge.awarded_at > 14.days.ago(now)
    return nil if badge

    {
      etat: "en_cours",
      faits: done_count,
      total: STEPS.size,
      pas: STEPS.map do |pas|
        {
          cle: pas,
          titre: I18n.t("missions.quest.steps.#{pas}.title"),
          aide: I18n.t("missions.quest.steps.#{pas}.hint"),
          fait: done?(pas),
          action: (liens[pas] && { libelle: I18n.t("missions.quest.steps.#{pas}.cta"), lien: liens[pas] })
        }
      end
    }
  end

  # Appelé après chaque pas : le badge tombe dès que les trois sont faits.
  def award_if_complete!(by: nil)
    return nil unless complete?
    MemberBadge.award!(member, BADGE, by: by)
  end
end
