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

  # Appelé après chaque pas : le badge tombe dès que les trois sont faits.
  def award_if_complete!(by: nil)
    return nil unless complete?
    MemberBadge.award!(member, BADGE, by: by)
  end
end
