module Api
  module V1
    # v2 : « Mes heures » (`MyTimesheetsReport`) : la plage, la part facturée, le
    # résumé par projet et mes lignes, calculés par la même requête que l'écran
    # v1 (`Reports::TimesheetQuery`, moi, le hub courant, #112).
    #
    #   GET /my/timesheets/report?preset=month|quarter|year|all ou from=&to=
    #   GET /my/timesheets/export (mêmes paramètres) : le CSV de la v1
    #   GET /my/timesheets/form : de quoi saisir (le panneau v1 « Nouveau timesheet »)
    #
    # Les écritures restent sur `POST /timesheets`, `PATCH /timesheets/{id}`
    # (`TimesheetEntriesController`) et `DELETE /recordings/{id}` (corbeille,
    # `Timesheet#trashable_by?`) : un seul chemin pour l'écran et les jetons.
    class MyTimesheetsReportsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        render json: { my_timesheets: rapport.as_json }
      end

      def export
        send_data rapport.to_csv, filename: rapport.csv_filename, type: "text/csv"
      end

      # Ce que le panneau v1 (`my_timesheets#tray`) donne au formulaire : les
      # projets pointables, groupés par type et alphabétiques, mes lignes du jour
      # (pour ne pas pointer deux fois), et le renvoi vers Terranova pour les
      # projets de design (2026-11-17).
      def form
        groupes = MyTimesheetsReport.trackable_projects(Current.user, Current.hub)
          .group_by { |p| I18n.t("enums.project_kind.#{p.kind}", default: p.kind.to_s.humanize) }
          .sort_by { |libelle, _| libelle.to_s.downcase }
        render json: { timesheet_form: {
          today: Date.current.iso8601,
          note_max: Timesheet::NOTE_MAX,
          designer_url: SemistoDesigner::TIME_ENTRIES_URL,
          groups: groupes.map { |libelle, projets| { label: libelle, projects: projets.map { |p| { id: p.id, name: p.name } } } },
          today_entries: MyTimesheetsReport.todays_timesheets(Current.user, Current.hub).map do |ts|
            { id: ts.recording.id, project: ts.recording.bucket&.name, hours: ts.hours.to_f,
              nature: ts.billable ? (ts.beyond_package ? "beyond_package" : "billable") : "volunteer" }
          end
        } }
      end

      private

      def rapport
        @rapport ||= MyTimesheetsReport.new(
          Current.user, Current.hub,
          MyTimesheetsReport.range(Current.user, preset: params[:preset], from: params[:from], to: params[:to])
        )
      end
    end
  end
end
