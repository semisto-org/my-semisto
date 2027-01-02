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
    finish = date(to) || Date.current
    free = date(from)
    preset = PRESETS.key?(preset.to_s) ? preset.to_s : (free ? nil : DEFAULT_PRESET)
    start = free || (preset && PRESETS[preset].call(finish)) || Timesheet.where(user: user).minimum(:worked_on) || finish
    Range.new(from: start, to: finish, preset: preset)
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
      # L'export CSV, sur la MÊME plage que l'écran (un export qui ignore le
      # filtre affiché est un piège) : `GET /api/v1/my/timesheets/export`.
      csv_url: "/api/v1/my/timesheets/export?#{{ from: range.from.iso8601, to: range.to.iso8601, preset: range.preset }.compact.to_query}"
    }
  end

  def csv_filename = "timesheets-#{range.from}-#{range.to}.csv"

  # 1163 : l'export CSV des timesheets (parité Basecamp), écrit une fois pour
  # l'écran v1 (`/my/timesheets.csv`) et l'API v2.
  #
  # ISC-1240 (#1242) : `beyond_package` EN PLUS de `billable`, jamais à sa
  # place : une heure hors forfait est facturable, les deux colonnes valent
  # « oui » ensemble. Un tableur qui somme la colonne `billable` continue
  # donc de donner le même total qu'avant cette colonne.
  def to_csv
    require "csv"
    CSV.generate(headers: true) do |csv|
      csv << %w[Date Projet Heures Facturable Hors_forfait Kilometres Phase Description]
      query.entries.sort_by { |e| e[:sheet].worked_on }.reverse.each do |e|
        ts = e[:sheet]
        # Le nom du projet, la phase et la note sont saisis par des personnes :
        # aucune cellule ne doit s'exécuter comme une formule (`CellCsv`).
        csv << [ ts.worked_on, HoursTargets.label(e[:project]), ts.hours, (ts.billable ? "oui" : "non"),
                 (ts.beyond_package ? "oui" : "non"),
                 ts.kilometers, ts.phase, ts.description ].map { |v| v.nil? ? nil : CellCsv.without_formula(v) }
      end
    end
  end

  # Les projets sur lesquels cette personne PEUT pointer dans ce hub : accessibles
  # (ISC-444), suivi du temps activé (#112), et actifs. Lus par le panneau v1
  # (`TimesheetTray`) et par la saisie v2 (`GET /my/timesheets/form`).
  def self.trackable_projects(user, hub)
    Project.accessible_to(user, hub).active
           .where(time_tracking_enabled: true)
           .to_a
           .sort_by { |p| p.name.to_s.downcase }
  end

  # Mes lignes du jour dans ce hub (une ligne d'heures n'a pas de hub : il se lit
  # par le projet de son recording), pour voir ce qui est déjà saisi avant d'en
  # ajouter une (2026-10-28, éviter les doublons).
  def self.todays_timesheets(user, hub)
    Timesheet.joins(:recording).merge(Recording.active.in_hub(hub))
             .where(user: user, worked_on: Date.current)
             .includes(recording: :bucket)
             .order(:created_at, :id)
             .to_a
  end

  private

  def paths = Rails.application.routes.url_helpers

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
    readable = Project.readable_in_hub(@user, @hub).where(id: rows.map { |r| r.subject.id }).pluck(:id).to_set
    rows.map do |row|
      project = row.subject
      {
        project_id: project.id, name: row.label,
        hours: row.hours, within_package_hours: row.within_package_hours,
        beyond_package_hours: row.beyond_package_hours, volunteer_hours: row.volunteer_hours,
        reporting_url: readable.include?(project.id) ? paths.project_reporting_path(project) : nil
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
        project: e[:project] && { id: e[:project].id, name: HoursTargets.label(e[:project]) },
        description: sheet.description.presence,
        hours: sheet.hours.to_f,
        nature: sheet.billable ? (sheet.beyond_package ? "beyond_package" : "billable") : "volunteer",
        kilometers: sheet.kilometers.to_i,
        # Des kilomètres déjà remboursés dans une note de frais ne se modifient plus.
        kilometers_locked: sheet.mileage_claim_id.present?,
        # La corbeille ne s'offre que si le serveur l'accepterait (`trashable_by?`).
        trashable: sheet.trashable_by?(@user),
        edit_url: paths.edit_timesheet_path(e[:recording])
      }
    end
  end
end
