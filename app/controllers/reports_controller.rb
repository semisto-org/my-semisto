class ReportsController < ApplicationController
  include EventCursor # #802 — pagination par curseur du rapport d'activité
  before_action :require_hub

  def index
    return if redirige_ecran_du_hub_vers_react

    @projects = current_hub.projects.active.order(:name)
    @hours_by_project = Hash.new(0.0)
    # #893 — `hors_demo` : les heures des projets de DÉMONSTRATION ne comptent
    # pas. Le total d'heures du hub est un chiffre qu'on lit pour décider ; y
    # mêler des heures inventées pour une présentation le rendrait faux.
    visible_recordings.hors_demo.where(recordable_type: "Timesheet").preload(:recordable, :bucket).each do |r|
      @hours_by_project[r.bucket] += r.recordable.hours.to_f
    end
    @total_hours = @hours_by_project.values.sum
    @hilltop = hilltop_cards
    @needles = mission_control_rows
  end

  # ISC-39 (art. 1161 #4) — ce qui arrive à échéance dans les jours qui viennent.
  def upcoming
    return if redirige_ecran_du_hub_vers_react

    @items = work_query.upcoming
  end

  # ISC-39 (art. 1161 #5) — en retard, groupé par ampleur du retard.
  def overdue
    return if redirige_ecran_du_hub_vers_react

    @buckets = work_query.overdue_buckets
  end

  # ISC-39 (art. 1161 #6) — le travail que personne n'a pris.
  def unassigned
    return if redirige_ecran_du_hub_vers_react

    @items = work_query.unassigned
  end

  # ISC-39 (art. 1161 #9) — tout le travail d'une personne, tous projets confondus.
  def person_assignments
    @people = work_query.hub_people
    @person = @people.find_by(id: params[:person_id]) || Current.user
    @items = work_query.assigned_to(@person)
  end

  # ISC-39 (art. 1161 #8) — messages, commentaires et mises à jour d'une personne,
  # tous projets confondus. Passe par `Event.visible_to` : un rapport n'est jamais
  # une porte dérobée vers un projet fermé.
  def person_activity
    @people = work_query.hub_people
    @person = @people.find_by(id: params[:person_id]) || Current.user
    @days = params[:days].presence&.to_i&.clamp(1, 365) || 30
    @events = person_activity_slice
    @next_cursor = next_event_cursor(@events, PERSON_ACTIVITY_LIMIT)
    @next_url = @next_cursor &&
      person_activity_report_page_path(event_cursor_params(@next_cursor, person_id: @person.id, days: @days))
  end

  # #802 — la TRANCHE suivante. Le rapport s'arrêtait à 200 événements sans le
  # dire : au-delà, l'activité d'une personne était simplement absente de son
  # propre rapport.
  def person_activity_page
    @people = work_query.hub_people
    @person = @people.find_by(id: params[:person_id]) || Current.user
    @days = params[:days].presence&.to_i&.clamp(1, 365) || 30
    @events = person_activity_slice(cursor: true)
    @next_cursor = next_event_cursor(@events, PERSON_ACTIVITY_LIMIT)
    @next_url = @next_cursor &&
      person_activity_report_page_path(event_cursor_params(@next_cursor, person_id: @person.id, days: @days))
    @frame_id = "rapport-activite-suite-#{params[:cursor_id]}"
    render "reports/person_activity_page", layout: false
  end

  # ISC-39 (art. 1161 #7) — travail créé et terminé dans le temps, filtrable par
  # type et par période. Les deux courbes ensemble : « on en crée plus qu'on n'en
  # termine » est la lecture utile, une seule série ne la donne pas.
  def throughput
    return if redirige_ecran_du_hub_vers_react

    @days = params[:days].presence&.to_i&.clamp(7, 365) || 30
    @kind = %w[all todo card].include?(params[:kind]) ? params[:kind] : "all"
    @series = Reports::ThroughputQuery.new(user: Current.user, hub: current_hub, days: @days, kind: @kind).series
    @added_total = @series.sum { |d| d[:added] }
    @completed_total = @series.sum { |d| d[:completed] }
  end

  # ISC-39b — financier global, par pôle et par projet, sur les vraies écritures
  # Administratio. C'est ce qui retire le stub compta de l'écran Rapports.
  def finance
    @year = params[:year].presence&.to_i || Date.current.year
    @years = finance_years
    @finance = Reports::FinanceQuery.new(hub: current_hub, from: Date.new(@year, 1, 1), to: Date.new(@year, 12, 31))
  end

  # ISC-39 (art. 1161 #10) + ISC-39b — timesheets par personne, projet et plage,
  # avec la coupe facturable / bénévole.
  def timesheets
    @to = parse_date(params[:to]) || Date.current
    @from = parse_date(params[:from]) || (@to - 30)
    @people = current_hub.users.where(kind: "human").par_nom.order(:email_address)
    @projects = current_hub.projects.active.includes(:pole).order(:name)
    @person = @people.find_by(id: params[:person_id])
    @project = @projects.find_by(id: params[:project_id])
    # Les dates lues, la personne et le projet que la garde a retrouvés dans le hub (les autres tombent).
    return if redirige_ecran_du_hub_vers_react(from: parse_date(params[:from])&.iso8601, to: parse_date(params[:to])&.iso8601,
                                               person_id: @person&.id, project_id: @project&.id)

    @timesheets = Reports::TimesheetQuery.new(
      user: Current.user, hub: current_hub, from: @from, to: @to, person: @person, project: @project
    )
  end

  # ISC-39 (art. 1161 #1) — le Lineup : ce qui est en jeu sur les semaines passées
  # et à venir. Navigation ← / → / Aujourd'hui, partagée avec le calendrier (§10.3).
  def lineup
    @weeks = params[:weeks].presence&.to_i&.clamp(2, 26) || 8
    @center = parse_date(params[:on]) || Date.current
    @from = (@center - (@weeks / 2).weeks).beginning_of_week
    @to = (@center + (@weeks / 2).weeks).end_of_week
    @bars = Reports::LineupQuery.new(user: Current.user, hub: current_hub, from: @from, to: @to).bars
  end

  private

  PERSON_ACTIVITY_LIMIT = 200

  # LE fil du rapport, écrit une fois : `person_activity` et sa suite doivent
  # lire exactement le même — filtres de personne et de période compris. Le tri
  # porte `id` en second critère, sans quoi deux événements de la même
  # microseconde perdraient leur ordre entre deux tranches, et l'un des deux
  # avec.
  def person_activity_slice(cursor: false)
    scope = Event.visible_to(Current.user, current_hub)
                 .where(actor_id: @person.id, created_at: @days.days.ago..)
    scope = after_event_cursor(scope) if cursor
    scope.includes(:actor, :target, :bucket)
         .order(created_at: :desc, id: :desc).limit(PERSON_ACTIVITY_LIMIT).to_a
  end

  # Une date invalide dans l'URL ne doit pas casser l'écran — on retombe sur le
  # défaut plutôt que de lever.
  def parse_date(value)
    Date.parse(value.to_s)
  rescue ArgumentError, TypeError
    nil
  end

  # Années réellement mouvementées — proposer 2019 sur un hub né en 2025 serait du
  # bruit. L'année courante est toujours offerte, même vide.
  def finance_years
    years = current_hub.expenses.distinct.pluck(Arel.sql("EXTRACT(YEAR FROM invoice_date)::int")) +
            current_hub.revenues.distinct.pluck(Arel.sql("EXTRACT(YEAR FROM date)::int"))
    (years.compact + [ Date.current.year ]).uniq.sort.reverse
  end

  def work_query = @work_query ||= Reports::WorkQuery.new(user: Current.user, hub: current_hub)

  # ISC-143 "Hilltop View" — cross-project grid of mini hill charts. Window:
  # only projects whose Hill Chart was updated in the last 90 days appear.
  HILLTOP_WINDOW = 90.days

  # Mission Control — l'aiguille de CHAQUE projet, du plus inquiétant au plus
  # tranquille. Chez eux, l'écran ne montre que les projets dont quelqu'un a
  # donné des nouvelles ; chez nous, un projet dont personne ne dit rien depuis
  # des semaines est lui-même une information — mais alors il faut le DIRE, pas
  # afficher un tiret. C'est ce tiret qui rendait la section muette.
  ATTENTION_ORDER = { "concerned" => 0, "some_risk" => 1, "on_track" => 2 }.freeze

  def mission_control_rows
    # La dernière aiguille de CHAQUE projet en une requête (DISTINCT ON), pas
    # une par projet : sur un hub de 120 projets, c'était 111 requêtes.
    derniere = NeedleUpdate.where(project_id: @projects.map(&:id))
                           .select("DISTINCT ON (project_id) needle_updates.*")
                           .order(:project_id, created_at: :desc, id: :desc)
                           .index_by(&:project_id)
    @projects.map { |project| { project: project, needle: derniere[project.id] } }
             .sort_by { |row| [ ATTENTION_ORDER.fetch(row[:needle]&.status, 3), row[:project].name ] }
  end

  def hilltop_cards
    recent_updates = visible_recordings.active
                              .where(recordable_type: "HillChartSnapshot")
                              .where(created_at: HILLTOP_WINDOW.ago..)
                              .group(:bucket_id).maximum(:created_at)
    return [] if recent_updates.empty?

    @projects.filter_map do |project|
      updated_at = recent_updates[project.id]
      next unless updated_at
      set = Recording.where(bucket: project, recordable_type: "Todoset").active.first
      next unless set
      lists = set.children.where(recordable_type: "Todolist").active.order(:position, :created_at)
                 .select { |l| l.recordable.tracked_on_hill? }
      next if lists.empty?
      { project: project, todoset: set, lists: lists, updated_at: updated_at }
    end
  end
end
