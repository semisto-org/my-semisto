# 2026-11-04 — LE PARCOURS D'UN FOOD FOREST HERO (étape 6) : son niveau, ses
# badges, son compteur. Tout est symbolique : aucun Semos (décision du
# 2026-11-03), et rien n'apparaît dans l'annuaire.
#
# LES NIVEAUX récompensent la présence dans la durée et les missions vécues,
# jamais les heures (avis de l'expert : des heures récompenseraient le temps
# libre, pas l'engagement). Seuils validés par Michael le 2026-11-03 :
#   Graine            — dès le premier engagement accepté ;
#   Pousse            — 3 mois de présence ;
#   Jeune arbre       — 2 missions vécues et 6 mois ;
#   Arbre             — 4 missions et 12 mois ;
#   Forêt comestible  — 8 missions et 24 mois.
# La présence se compte depuis le premier engagement accepté.
#
# LE COMPTEUR ne redescend jamais (pas de série à perdre, avis de l'expert) :
# le nombre de mois où le Hero a semé (une heure pointée sur une mission, ou
# une nouvelle donnée).
class HeroJourney
  Level = Data.define(:key, :months, :missions)
  LEVELS = [
    Level.new(key: "graine", months: 0, missions: 1),
    Level.new(key: "pousse", months: 3, missions: 1),
    Level.new(key: "jeune_arbre", months: 6, missions: 2),
    Level.new(key: "arbre", months: 12, missions: 4),
    Level.new(key: "foret", months: 24, missions: 8)
  ].freeze

  attr_reader :member

  def initialize(member, on: Date.current)
    @member = member
    @on = on
  end

  def hero? = lived_assignments.any?

  def started_on
    @started_on ||= lived_assignments.filter_map { _1.engagement_accepted_at&.to_date }.min
  end

  def months_present
    return 0 unless started_on
    ((@on.year * 12 + @on.month) - (started_on.year * 12 + started_on.month)) - (@on.day < started_on.day ? 1 : 0)
  end

  def missions_lived = lived_assignments.map(&:mission_id).uniq.size

  def level
    return nil unless hero?
    LEVELS.reverse.find { |l| months_present >= l.months && missions_lived >= l.missions }
  end

  def next_level
    return LEVELS.first unless hero?
    LEVELS[LEVELS.index(level) + 1]
  end

  # Ce qui manque pour le niveau suivant, en mois et en missions.
  def missing_for_next
    nxt = next_level
    return nil unless nxt
    { months: [ nxt.months - months_present, 0 ].max, missions: [ nxt.missions - missions_lived, 0 ].max }
  end

  # Les mois où il a semé : une heure « Semos » sur le projet d'une de ses
  # missions, ou une nouvelle de mission. Ne redescend jamais.
  def sown_months
    @sown_months ||= begin
      months = MissionUpdate.where(author_id: member.id).pluck(:month).map { _1.beginning_of_month }
      if (user = member.user) && (project_ids = lived_assignments.filter_map { _1.mission.project_id }).any?
        sheet_ids = Recording.active.where(recordable_type: "Timesheet", bucket_id: project_ids).select(:recordable_id)
        months += Timesheet.where(id: sheet_ids, user_id: user.id, billable: false).pluck(:worked_on).map(&:beginning_of_month)
      end
      months.uniq.size
    end
  end

  def lived_assignments
    @lived_assignments ||= member.mission_assignments.includes(:mission).where.not(engagement_accepted_at: nil).to_a
  end

  # Les badges que ses gestes ont mérités (en plus de « Semeur », donné par la
  # quête du Welcome Day).
  def earned_keys
    keys = []
    keys << "premier_pas" if hero?
    keys << "accomplie" if lived_assignments.any? { _1.end_kind == "completed" }
    keys << "relais" if lived_assignments.any? { _1.end_kind == "handover" && _1.handover_note.present? }
    keys << "conteur" if MissionUpdate.where(author_id: member.id).count >= 3
    keys << "idees" if Mission.where(created_by_id: member.id, status: %w[open filled completed]).where.not(proposed_at: nil).exists?
    keys << "pilier" if months_present >= 12
    keys
  end

  # Inscrit les badges mérités (une fois, avec leur date).
  def award_due!
    (earned_keys - member.member_badges.pluck(:key)).map { MemberBadge.award!(member, _1) }
  end
end
