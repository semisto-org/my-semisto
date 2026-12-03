# v2 : « Mes heures » (`MyTimesheetsController#index` en v1, #747), en lecture,
# pour l'app React. Le calcul n'est pas réécrit : c'est `Reports::TimesheetQuery`,
# la source unique des trois écrans (« Mes heures », Reporting, profil), avec la
# même personne (moi), le même hub et la règle #112 (`tracked_only`).
#
# La plage se résout ici, une fois, pour l'écran v1 et pour l'API : un preset
# (le mois, le trimestre, l'année, tout) ou deux dates libres, qui priment.
class MyTimesheetsReport
  # Un preset est une DATE de début ; « aujourd'hui » (ou `to`) est toujours la fin.
  PRESETS = {
    "month" => ->(today) { today.beginning_of_month },
    "quarter" => ->(today) { today.beginning_of_quarter },
    "year" => ->(today) { today.beginning_of_year },
    "all" => ->(_today) { nil } # nil = depuis toujours
  }.freeze

  DEFAULT_PRESET = "year"

  Range = Struct.new(:from, :to, :preset, keyword_init: true)

  # La plage demandée. Une date illisible est ignorée, jamais une erreur.
  # « Tout » commence à la première heure jamais pointée par cette personne :
  # une date arbitraire (1970) ferait un champ absurde et une URL qui ne dit rien.
  def self.range(user, preset: nil, from: nil, to: nil)
    fin = date(to) || Date.current
    libre = date(from)
    preset = PRESETS.key?(preset.to_s) ? preset.to_s : (libre ? nil : DEFAULT_PRESET)
    debut = libre || (preset && PRESETS[preset].call(fin)) || Timesheet.where(user: user).minimum(:worked_on) || fin
    Range.new(from: debut, to: fin, preset: preset)
  end

  # `ArgumentError` et non `Date::Error` seul (sa sous-classe) : au-delà de 128
  # caractères, `Date.iso8601` lève un `ArgumentError` nu, qui donnait un 500.
  def self.date(value)
    Date.iso8601(value.to_s) if value.present?
  rescue ArgumentError
    nil
  end

  attr_reader :query, :range

  def initialize(user, hub, range)
    @user = user
    @hub = hub
    @range = range
    @query = Reports::TimesheetQuery.new(user: user, hub: hub, from: range.from, to: range.to, person: user, tracked_only: true)
  end

  def as_json(*)
    {
      from: range.from.iso8601, to: range.to.iso8601, preset: range.preset,
      ratio: ratio,
      by_project: by_project,
      entries: entries,
      # L'export CSV de la v1, sur la MÊME plage que l'écran (un export qui ignore le
      # filtre affiché est un piège).
      csv_url: "/my/timesheets.csv?#{{ from: range.from.iso8601, to: range.to.iso8601, preset: range.preset }.compact.to_query}"
    }
  end

  private

  def chemins = Rails.application.routes.url_helpers

  # La part facturée (#747) : `share` est nil sans aucune heure (« 0 % » serait
  # faux), `value_cents` nil sans aucun taux (« 0 € » dirait que ça ne vaut rien).
  def ratio
    {
      share: query.billable_share,
      total_hours: query.total_hours,
      within_package_hours: query.within_package_hours,
      beyond_package_hours: query.beyond_package_hours,
      volunteer_hours: query.volunteer_hours,
      billable_hours: query.billable_hours,
      value_cents: query.valued? ? query.billable_value_cents : nil,
      valued_hours: query.valued? ? query.valued_hours : nil
    }
  end

  # Par projet, le plus chargé d'abord. Le lien vers le Reporting ne s'offre que
  # là où la porte s'ouvrirait (`readable_in_hub`), comme en v1.
  def by_project
    rows = query.by_project
    lisibles = Project.readable_in_hub(@user, @hub).where(id: rows.map { |r| r.subject.id }).pluck(:id).to_set
    rows.map do |row|
      projet = row.subject
      {
        project_id: projet.id, name: row.label,
        hours: row.hours, within_package_hours: row.within_package_hours,
        beyond_package_hours: row.beyond_package_hours, volunteer_hours: row.volunteer_hours,
        reporting_url: lisibles.include?(projet.id) ? chemins.project_reporting_path(projet) : nil
      }
    end
  end

  # Mes lignes, de la plus récente à la plus ancienne (le même ordre que la v1).
  def entries
    query.entries.sort_by { |e| [ e[:sheet].worked_on, e[:recording].id ] }.reverse.map do |e|
      sheet = e[:sheet]
      {
        id: e[:recording].id,
        worked_on: sheet.worked_on.iso8601,
        project: e[:project] && { id: e[:project].id, name: e[:project].name },
        description: sheet.description.presence,
        hours: sheet.hours.to_f,
        nature: sheet.billable ? (sheet.beyond_package ? "beyond_package" : "billable") : "volunteer",
        kilometers: sheet.kilometers.to_i,
        # Des kilomètres déjà remboursés dans une note de frais ne se modifient plus.
        kilometers_locked: sheet.mileage_claim_id.present?,
        edit_url: chemins.edit_timesheet_path(e[:recording])
      }
    end
  end
end
