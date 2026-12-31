# Redesign 2026-10-24 (PR 10) — LA SAISON, à côté de la date de l'accueil.
# Semisto travaille avec le vivant : le moment de l'année dit ce qu'on fait au
# jardin, et c'est ce qui donne à l'accueil une voix qui n'est qu'à nous.
# Bornes astronomiques arrondies (hémisphère nord) : 21/3, 21/6, 23/9, 21/12.
module SeasonsHelper
  def day_season(date = hub_today)
    md = [ date.month, date.day ]
    if (md <=> [ 3, 21 ]) >= 0 && (md <=> [ 6, 21 ]).negative? then :printemps
    elsif (md <=> [ 6, 21 ]) >= 0 && (md <=> [ 9, 23 ]).negative? then :ete
    elsif (md <=> [ 9, 23 ]) >= 0 && (md <=> [ 12, 21 ]).negative? then :automne
    else :hiver
    end
  end

  # « Automne · la saison des plantations commence »
  def season_phrase(date = hub_today)
    season = day_season(date)
    t("accueils.saisons.ligne", name: t("accueils.saisons.#{season}.nom"), gesture: t("accueils.saisons.#{season}.geste"))
  end

  private

  def hub_today
    zone = Current.hub.try(:timezone).presence
    zone ? Time.current.in_time_zone(zone).to_date : Date.current
  end
end
