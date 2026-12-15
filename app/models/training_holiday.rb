# Phase 6b.2 — référentiel hub-scopé : un jour sans formation du hub (congé,
# vacances scolaires…). Legacy `academy/holiday` → `TrainingHoliday`. L'ancienne
# app était mono-lab (table triviale : une seule colonne `date`, unique) ; ici
# c'est multi-hub, donc un congé est hub-scopé. Patron Tag/Pole +
# TrainingLocation/TrainingType : donnée hub-scopée pure (belongs_to :hub +
# scope_regime :hub, ISC-204), refuse la création sans hub. PAS un recordable :
# un référentiel n'est pas du contenu de projet (exclu de l'API — cf. note de PR).
#
# `date` = le jour concerné (unique dans le hub). `label` = nom FR optionnel pour
# la lisibilité (ex. « Vacances de Pâques ») — le legacy ne l'avait pas, il reste
# donc facultatif.
#
# 2026-10-28 (Michael) — ce sont les « Congés scolaires » du HUB : ils se posent
# dans les Paramètres du hub (`HubSettings::SchoolHolidaysController`), teintent
# le calendrier global et restent lus par la frise d'Academy (sans compter comme
# conflits). La table garde son nom (et l'API son chemin `/academio/holidays`).
class TrainingHoliday < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204

  # Prochains congés d'abord — utilisé par le planning et la liste de gestion.
  scope :upcoming, -> { where("date >= ?", Date.current).order(:date) }

  validates :date, presence: true, uniqueness: { scope: :hub_id }

  # Une période refusée : pas de début, ou une fin avant le début. L'écran la
  # dit en alerte, l'API en 422 — la règle, elle, n'existe qu'ici.
  class InvalidPeriod < StandardError; end

  MAX_DAYS = 366

  # Compresse des congés en plages de jours consécutifs partageant le même
  # libellé — « 6 juil. – 23 août » plutôt que 49 pastilles. Rend des tableaux
  # [premier_jour, dernier_jour, libellé]. Source unique de la PÉRIODE : le
  # planning, la liste des congés, leur suppression et l'API la lisent ici.
  def self.ranges(holidays)
    holidays.sort_by(&:date).chunk_while { |a, b|
      b.date == a.date + 1 && a.label.to_s == b.label.to_s
    }.map { |chunk| [ chunk.first.date, chunk.last.date, chunk.first.label.presence ] }
  end

  # Pose TOUTE la plage début→fin d'un coup (une ligne par jour). Fin vide = un
  # seul jour. Idempotent : un jour déjà posé est sauté, donc chevaucher une
  # période existante ne casse rien. Rend le nombre de jours réellement ajoutés.
  # Partagé par l'écran (`Academio::HolidaysController`) et l'API.
  def self.create_period!(hub:, starts_on:, ends_on: nil, label: nil)
    raise InvalidPeriod if starts_on.blank?

    ends_on = starts_on if ends_on.blank?
    raise InvalidPeriod if ends_on < starts_on
    # Une période ne dépasse pas une année : sans plafond, une date de fin
    # lointaine insérerait des centaines de milliers de lignes d'un coup.
    raise InvalidPeriod if (ends_on - starts_on).to_i + 1 > MAX_DAYS

    existing = hub.training_holidays.where(date: starts_on..ends_on).pluck(:date).to_set
    # Sans libellé : "" et non nil. `insert_all` passe outre la valeur par défaut
    # de la colonne (NOT NULL, défaut ""), si bien qu'un nil levait une erreur
    # 500 sur toute période posée sans libellé.
    rows = (starts_on..ends_on).reject { |d| existing.include?(d) }
                               .map { |d| { hub_id: hub.id, date: d, label: label.to_s.strip } }
    insert_all(rows) if rows.any?
    rows.size
  end

  # Supprime la PÉRIODE ENTIÈRE dont ce jour fait partie — pas le seul jour.
  # On recompose exactement la plage que l'écran montre (jours consécutifs +
  # même libellé) et on la supprime. Rend le nombre de jours supprimés.
  def destroy_period!
    range = self.class.ranges(hub.training_holidays.order(:date).to_a)
                .find { |first, last, _| (first..last).cover?(date) }

    scope = hub.training_holidays
    if range
      first, last, period_label = range
      scope = scope.where(date: first..last)
      # `label` est nil quand la période n'en porte pas — nil et "" doivent tomber ensemble.
      scope = period_label.present? ? scope.where(label: period_label) : scope.where(label: [ nil, "" ])
    else
      scope = scope.where(id: id)
    end

    scope.destroy_all.size
  end
end
