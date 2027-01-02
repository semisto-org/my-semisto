module Api
  module V1
    # Rapports (ISC-39 / art. 1161) par l'API — le miroir exact des écrans
    # /reports : mêmes requêtes (Reports::WorkQuery, ThroughputQuery,
    # FinanceQuery), même visibilité (Recording.visible_to en SQL). L'API ne
    # donne pas plus que l'UI au même utilisateur — et pas moins : c'est la
    # brique qui manquait au CLI (`terranova reports …`).
    class ReportsController < BaseController
      before_action -> { require_scope!(:projecto) }

      # Ce qui arrive à échéance (aujourd'hui inclus). `within_days` borné à
      # l'année : un horizon infini n'est pas un rapport, c'est un dump.
      def upcoming
        within = (params[:within_days].presence&.to_i || 14).clamp(1, 365)
        render json: { horizon_days: within, items: work_query.upcoming(within: within.days).map { |i| item_json(i) } }
      end

      # En retard, groupé par ampleur du retard — l'ordre des clés est celui
      # de l'écran (today, this_week, last_week, older).
      def overdue
        buckets = work_query.overdue_buckets.transform_values { |items| items.map { |i| item_json(i) } }
        render json: { buckets: buckets, total: buckets.values.sum(&:size) }
      end

      def unassigned
        render json: { items: work_query.unassigned.map { |i| item_json(i) } }
      end

      # Le travail assigné à quelqu'un — défaut : le porteur du jeton.
      def assignments
        people = work_query.hub_people
        person = params[:person_id].present? ? people.find_by(id: params[:person_id]) : Current.user
        return render_error("person_not_found", :not_found) if person.nil?

        render json: { person: { id: person.id, name: person.full_name, display_name: person.display_name,
                                 me: person.id == Current.user.id },
                       items: work_query.assigned_to(person).map { |i| item_json(i) } }
      end

      # Les personnes du hub qu'un rapport « par personne » peut viser (le sélecteur
      # de la v1 `reports/person_assignments` et `person_activity`) : les humains du
      # hub, par nom. Rien de plus que ce que l'écran liste.
      def people
        render json: { people: work_query.hub_people.map { |u| { id: u.id, display_name: u.display_name, me: u.id == Current.user.id } } }
      end

      # Travail terminé par jour (débit) — mêmes bornes que l'écran.
      def throughput
        days = (params[:days].presence&.to_i || 30).clamp(7, 365)
        kind = %w[all todo card].include?(params[:kind]) ? params[:kind] : "all"
        series = Reports::ThroughputQuery.new(user: Current.user, hub: current_hub, days: days, kind: kind).series
        render json: { days: days, kind: kind, series: series }
      end

      # La synthèse du hub (v1 `reports#index`) : le total d'heures enregistrées et
      # les heures par projet. Mêmes règles que l'écran : heures vues avec MES
      # droits (`Recording.visible_to`), projets de démonstration exclus. Seule
      # différence, par prudence : la liste des projets se limite à ceux que je
      # peux lire (`Project.readable_in_hub`), là où l'écran v1 nomme tous les
      # projets actifs du hub. L'écran Hill Chart (« Hilltop View ») reste en v1.
      def overview
        projects = Project.readable_in_hub(Current.user, Current.hub).active.order(:name).to_a
        hours = Hash.new(0.0)
        Recording.visible_to(Current.user, Current.hub).outside_demo
                 .where(recordable_type: "Timesheet").preload(:recordable).each do |r|
          hours[r.bucket_id] += r.recordable.hours.to_f
        end
        render json: {
          total_hours: hours.values.sum.round(2),
          projects: projects.map { |p| { id: p.id, name: p.name, hours: hours[p.id].round(2) } }
        }
      end

      # Timesheets par personne, projet et plage, avec la coupe facturable /
      # bénévole (v1 `reports#timesheets`, `Reports::TimesheetQuery`). Les
      # filtres (`people`, `projects`) sont rendus avec le rapport.
      def timesheets
        to = parse_date(params[:to]) || Date.current
        from = parse_date(params[:from]) || (to - 30)
        people = Current.hub.users.where(kind: "human").by_name.order(:email_address).to_a
        projects = Project.readable_in_hub(Current.user, Current.hub).active.order(:name).to_a
        person = people.find { |u| u.id == params[:person_id].to_i } if params[:person_id].present?
        project = projects.find { |p| p.id == params[:project_id].to_i } if params[:project_id].present?
        query = Reports::TimesheetQuery.new(user: Current.user, hub: Current.hub, from: from, to: to,
                                            person: person, project: project)
        render json: {
          from: from.iso8601, to: to.iso8601,
          person_id: person&.id, project_id: project&.id,
          people: people.map { |u| { id: u.id, display_name: u.display_name } },
          projects: projects.map { |p| { id: p.id, name: HoursTargets.label(p) } },
          ratio: {
            share: query.billable_share,
            total_hours: query.total_hours,
            within_package_hours: query.within_package_hours,
            beyond_package_hours: query.beyond_package_hours,
            volunteer_hours: query.volunteer_hours,
            billable_hours: query.billable_hours,
            value_cents: query.valued? ? query.billable_value_cents : nil,
            valued_hours: query.valued? ? query.valued_hours : nil
          },
          by_person: query.by_person.map { |r| timesheet_row_json(r, r.subject.id) },
          by_project: query.by_project.map { |r| timesheet_row_json(r, r.subject.id) }
        }
      end

      # La Frise (v1 `reports#lineup`) : une ligne par projet qui a du daté sur la
      # fenêtre (échéances de to-dos et de cartes, événements), jalons pointés.
      # Même requête que l'écran (`Reports::LineupQuery`, `Recording.visible_to`) ;
      # mêmes bornes : 2 à 26 semaines, centrées sur `on` (défaut : aujourd'hui).
      def lineup
        weeks = (params[:weeks].presence&.to_i || 8).clamp(2, 26)
        center = parse_date(params[:on]) || Date.current
        from = (center - (weeks / 2).weeks).beginning_of_week
        to = (center + (weeks / 2).weeks).end_of_week
        bars = Reports::LineupQuery.new(user: Current.user, hub: Current.hub, from: from, to: to).bars
        today_percent = ((Date.current - from).to_f / (to - from) * 100).clamp(0, 100).round(2)
        render json: {
          weeks: weeks, on: center.iso8601, from: from.iso8601, to: to.iso8601, today_percent: today_percent,
          bars: bars.map do |bar|
            {
              project: { id: bar.project.id, name: bar.project.name },
              starts_on: bar.starts_on.iso8601, ends_on: bar.ends_on.iso8601,
              offset_percent: bar.offset_percent(from, to).round(2), width_percent: bar.width_percent(from, to).round(2),
              milestones: bar.milestones.map do |m|
                { date: m.date.iso8601, title: m.title, kind: m.kind,
                  percent: ((m.date - from).to_f / (to - from) * 100).clamp(0, 100).round(2) }
              end
            }
          end
        }
      end

      # Le rapport Finances (v1 `reports#finance`) : recettes, dépenses et solde de
      # l'exercice, global, par pôle et par projet, en centimes HT. Même droit que
      # l'écran v1 : tout membre du hub, qui n'exige que `reports#index` (`require_hub`) ;
      # l'API y ajoute le scope `projecto` comme les autres rapports. Les montants
      # sont ceux de `Reports::FinanceQuery`, jamais recalculés ici.
      def finance
        year = (params[:year].presence&.to_i || Date.current.year).clamp(1900, 2200)
        query = Reports::FinanceQuery.new(hub: Current.hub, from: Date.new(year, 1, 1), to: Date.new(year, 12, 31))
        render json: {
          year: year, years: finance_years,
          total_revenues_cents: query.total_revenues_cents.to_i,
          total_expenses_cents: query.total_expenses_cents.to_i,
          balance_cents: query.balance_cents.to_i,
          unallocated_expenses_cents: query.unallocated_expenses_cents.to_i,
          by_pole: query.by_pole.map { |l| finance_line_json(l) },
          by_project: finance_by_project_json(query.by_project)
        }
      end

      # La « Hilltop View » (v1 `reports#index`) : les Hill Charts du hub sur une
      # page. Fenêtre de 90 jours : seuls les projets dont un Hill Chart a été
      # mis à jour depuis y figurent, avec leurs listes suivies. Vu avec MES
      # droits (`Recording.visible_to`) et sur les projets que je peux lire.
      def hilltop
        visible = Recording.visible_to(Current.user, Current.hub).active
        recent = visible.where(recordable_type: "HillChartSnapshot", created_at: HILLTOP_WINDOW.ago..)
                           .group(:bucket_id).maximum(:created_at)
        projects = Project.readable_in_hub(Current.user, Current.hub).active.order(:name).select { |p| recent.key?(p.id) }
        todosets = visible.where(recordable_type: "Todoset", bucket_id: projects.map(&:id)).order(:id).to_a.uniq(&:bucket_id).index_by(&:bucket_id)
        lists = visible.where(recordable_type: "Todolist", parent_id: todosets.values.map(&:id))
                         .includes(:recordable).order(:position, :created_at).to_a.group_by(&:parent_id)
        cards = projects.filter_map do |project|
          todoset = todosets[project.id] or next
          followed = (lists[todoset.id] || []).select { |l| l.recordable.tracked_on_hill? }
          next if followed.empty?
          {
            project: { id: project.id, name: project.name }, todoset_id: todoset.id,
            updated_at: recent[project.id].iso8601,
            lists: followed.map { |l| { id: l.id, title: l.title, position: l.recordable.hill_position.to_i, color: l.recordable.hill_color_or_default } }
          }
        end
        render json: { window_days: HILLTOP_WINDOW.in_days.to_i, cards: cards }
      end

      private

      HILLTOP_WINDOW = 90.days

      # Années réellement mouvementées, l'année courante toujours offerte (v1 `finance_years`).
      def finance_years
        years = Current.hub.expenses.distinct.pluck(Arel.sql("EXTRACT(YEAR FROM invoice_date)::int")) +
                 Current.hub.revenues.distinct.pluck(Arel.sql("EXTRACT(YEAR FROM date)::int"))
        (years.compact + [ Date.current.year ]).uniq.sort.reverse
      end

      OTHER_PROJECTS = "Autres projets".freeze

      # Par prudence, comme le rapport « Mes feuilles de temps » : le nom et les
      # montants d'un projet ne sortent que s'il m'est lisible (`readable_in_hub`).
      # Les autres s'agrègent sous une seule ligne « Autres projets » : les totaux
      # du rapport ne changent pas, seule la ventilation se tait.
      def finance_by_project_json(lines)
        readable = Project.readable_in_hub(Current.user, Current.hub).where(id: lines.map(&:project_id)).pluck(:id).to_set
        visible, other = lines.partition { |l| readable.include?(l.project_id) }
        json = visible.map { |l| finance_line_json(l) }
        if other.any?
          json << finance_line_json(Reports::FinanceQuery::Line.new(
            label: OTHER_PROJECTS, expenses_cents: other.sum { |l| l.expenses_cents.to_i }, revenues_cents: other.sum { |l| l.revenues_cents.to_i }
          ))
        end
        json
      end

      def finance_line_json(line)
        { label: line.label, revenues_cents: line.revenues_cents.to_i, expenses_cents: line.expenses_cents.to_i,
          balance_cents: line.balance_cents.to_i }
      end

      def timesheet_row_json(row, id)
        { id: id, label: row.label, hours: row.hours, within_package_hours: row.within_package_hours,
          beyond_package_hours: row.beyond_package_hours, volunteer_hours: row.volunteer_hours }
      end

      def parse_date(value)
        Date.parse(value.to_s)
      rescue ArgumentError, TypeError
        nil
      end

      def work_query = @work_query ||= Reports::WorkQuery.new(user: Current.user, hub: current_hub)

      def item_json(item)
        {
          id: item.recording.id,
          kind: item.kind,
          title: item.title,
          due_on: item.due_on,
          project: { id: item.project.id, name: item.project.name },
          assignees: item.assignees.map { |u| { id: u.id, name: u.full_name, display_name: u.display_name } }
        }
      end
    end
  end
end
