# LE calendrier d'une règle de récurrence — « cette date tombe-t-elle sur la
# règle ? » et « quelle est la suivante ? », sur des Dates nues (#601).
#
# Le calcul vivait dans `RecurrenceExpander`, mêlé à la matérialisation des
# instances d'événement (des Times, une durée, des participants). Les to-dos ont
# besoin du MÊME calcul sur des `due_on` (des Dates, pas d'heure) : le sortir ici
# était la seule façon de ne pas en avoir deux — et deux calendriers qui
# divergent, ça ne rougit nulle part, ça décale juste les occurrences d'un jour.
#
# Volontairement sans état ni base de données : on lui donne une règle, une
# config et une ancre, il répond des dates. Ce sont ses appelants
# (`RecurrenceExpander` pour le calendrier, `TodoSeries` pour les tâches) qui
# savent quoi en faire.
class RecurrenceSchedule
  ICAL_DAYS = %w[SU MO TU WE TH FR SA].freeze

  # Garde-fou : une règle inconnue ou une ancre absurde ne doit pas faire
  # tourner la boucle indéfiniment. 4000 jours ≈ 11 ans de pas quotidien.
  MAX_STEPS = 4000

  attr_reader :rule, :config, :anchor

  def initialize(rule:, anchor:, config: {})
    @rule = rule.to_s
    @anchor = anchor.to_date
    @config = config || {}
  end

  def recurring? = rule.present? && rule != "none"

  # `date` tombe-t-elle sur la règle, l'ancre servant d'origine ?
  def matches?(date)
    d = date.to_date
    case rule
    when "daily"
      true
    when "weekday"
      (1..5).cover?(d.wday)
    when "weekly"
      d.wday == anchor.wday
    when "biweekly"
      d.wday == anchor.wday && ((d - anchor).to_i / 7).even?
    when "monthly", "monthly_by_weekday"
      d.day == anchor.day
    when "yearly"
      d.month == anchor.month && d.day == anchor.day
    when "weekly_custom"
      matches_weekly_custom?(d)
    when "monthly_custom"
      matches_monthly_custom?(d)
    else
      false
    end
  end

  # La première date de la règle STRICTEMENT après `date`, ou nil si la règle
  # ne récurre pas (ou si `until_date` la borne avant).
  def next_after(date, until_date: nil)
    return nil unless recurring?
    cursor = date.to_date + 1
    limit = until_date&.to_date
    steps = 0
    while steps < MAX_STEPS
      return nil if limit && cursor > limit
      return cursor if matches?(cursor)
      cursor += 1
      steps += 1
    end
    nil
  end

  # Toutes les dates de la règle depuis l'ancre (incluse si elle tombe dessus)
  # jusqu'à `horizon` inclus.
  def occurrences_until(horizon)
    return [] unless recurring?
    stop = horizon.to_date
    dates = []
    cursor = anchor
    steps = 0
    while cursor <= stop && steps < MAX_STEPS
      dates << cursor if matches?(cursor)
      cursor += 1
      steps += 1
    end
    dates
  end

  private

  def interval
    [ config["interval"].to_i, 1 ].max
  end

  def matches_weekly_custom?(date)
    days = Array(config["weekdays"]).map { |d| ICAL_DAYS.index(d) }.compact
    on_day = days.empty? ? date.wday == anchor.wday : days.include?(date.wday)
    weeks = ((date.beginning_of_week(:monday) - anchor.beginning_of_week(:monday)).to_i / 7)
    on_day && (weeks % interval).zero?
  end

  def matches_monthly_custom?(date)
    monthday = config["monthday"].presence&.to_i || anchor.day
    months = (date.year * 12 + date.month) - (anchor.year * 12 + anchor.month)
    date.day == monthday && (months % interval).zero?
  end
end
