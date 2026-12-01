# Récurrence série/instances — le vocabulaire PARTAGÉ entre les recordables qui
# se répètent (#601).
#
# La palette des dix options est celle de l'article 1120 de Basecamp, relevée
# pour le calendrier (ISC-165). Quand les to-dos ont eu besoin de la même
# (« Repeat », article 1077), la question n'était pas « laquelle recopier » mais
# « où la poser pour qu'il n'y en ait qu'une ». Deux tableaux d'options auraient
# dérivé le jour où l'un gagne un cran : le calendrier proposerait « toutes les
# trois semaines » et les tâches non, sans que rien ne rougisse.
#
# Le modèle qui inclut ce concern doit porter les colonnes `recurrence`,
# `recurrence_config`, `recurrence_role`, `recurrence_until` et `series_id`
# (mêmes noms partout — c'est l'autre moitié du vocabulaire unique).
#
# Ce que le concern ne fait PAS : l'association série↔instances (la classe et la
# clé étrangère lui appartiennent) et le calcul des dates (`RecurrenceSchedule`).
module Recurring
  extend ActiveSupport::Concern

  # Liste EXACTE des options « Repeat » de Basecamp 5 (article 1120). La valeur
  # stockée est la clé canonique ; le libellé est rendu en FR (design).
  #   none                 → Ne pas répéter
  #   daily                → Tous les jours
  #   weekday              → Chaque jour de semaine (lun.–ven.)
  #   weekly               → Toutes les semaines
  #   biweekly             → Une semaine sur deux
  #   monthly_by_weekday   → Chaque mois, le Nᵉ jour de semaine
  #   monthly              → Chaque mois, le N
  #   yearly               → Tous les ans
  #   weekly_custom        → Hebdomadaire personnalisé…
  #   monthly_custom       → Mensuel personnalisé…
  RECURRENCES = %w[
    none daily weekday weekly biweekly monthly_by_weekday monthly yearly
    weekly_custom monthly_custom
  ].freeze

  # Mapping clé → RRULE (iCal). Les options « custom » dérivent leur RRULE de
  # recurrence_config (intervalle, jours de semaine, jour du mois).
  RRULES = {
    "daily"              => "FREQ=DAILY",
    "weekday"            => "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR",
    "weekly"             => "FREQ=WEEKLY",
    "biweekly"           => "FREQ=WEEKLY;INTERVAL=2",
    "monthly"            => "FREQ=MONTHLY",
    "monthly_by_weekday" => "FREQ=MONTHLY",
    "yearly"             => "FREQ=YEARLY"
  }.freeze

  RECURRENCE_ROLES = %w[standalone series instance].freeze

  included do
    validates :recurrence, inclusion: { in: RECURRENCES }
    validates :recurrence_role, inclusion: { in: RECURRENCE_ROLES }

    scope :series_parents, -> { where(recurrence_role: "series") }
  end

  class_methods do
    def recurrence_label(recurrence)
      I18n.t("schedule.recurrence.#{recurrence}", default: recurrence.to_s.humanize)
    end

    # Options du menu « Répéter » dans l'ordre exact de l'article 1120.
    def recurrence_options
      RECURRENCES.map { |key| [ recurrence_label(key), key ] }
    end

    # La valeur soumise, ou "none" si elle n'est pas de la palette : un formulaire
    # forgé ne pose pas une règle que le moteur ne saurait pas dérouler.
    def sanitize_recurrence(value)
      val = value.presence || "none"
      RECURRENCES.include?(val) ? val : "none"
    end
  end

  def recurring?  = recurrence.present? && recurrence != "none"
  def series?     = recurrence_role == "series"
  def instance?   = recurrence_role == "instance"
  def standalone? = recurrence_role == "standalone"

  def recurrence_label = self.class.recurrence_label(recurrence)

  # Court libellé ↻ pour les chips de grille/liste (nil si ponctuel).
  def recurrence_chip = recurring? ? recurrence_label : nil

  # RRULE iCal (ISC-170). Les variantes « custom » dérivent la règle de la config.
  def rrule
    return custom_rrule if recurrence == "weekly_custom" || recurrence == "monthly_custom"
    RRULES[recurrence]
  end

  private

  # Construit une RRULE depuis recurrence_config :
  #   weekly_custom  → { "interval" => 2, "weekdays" => ["MO","WE"] }
  #   monthly_custom → { "interval" => 3, "monthday" => 15 }
  def custom_rrule
    cfg = recurrence_config || {}
    interval = cfg["interval"].to_i
    interval = 1 if interval < 1
    if recurrence == "weekly_custom"
      days = Array(cfg["weekdays"]).join(",").presence
      [ "FREQ=WEEKLY", ("INTERVAL=#{interval}" if interval > 1), ("BYDAY=#{days}" if days) ].compact.join(";")
    else # monthly_custom
      day = cfg["monthday"].presence
      [ "FREQ=MONTHLY", ("INTERVAL=#{interval}" if interval > 1), ("BYMONTHDAY=#{day}" if day) ].compact.join(";")
    end
  end
end
