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
        render json: { my_timesheets: report.as_json }
      end

      def export
        send_data report.to_csv, filename: report.csv_filename, type: "text/csv"
      end

      # What the form needs: where hours can be noted (`HoursTargets`: pôles,
      # collective life, Academy activities; design projects are noted in
      # Terranova), and my lines of the day, so as not to note them twice.
      def form
        render json: { timesheet_form: {
          today: Date.current.iso8601,
          note_max: Timesheet::NOTE_MAX,
          designer_url: SemistoDesigner::TIME_ENTRIES_URL,
          groups: HoursTargets.new(Current.user, Current.hub).groups,
          today_entries: MyTimesheetsReport.todays_timesheets(Current.user, Current.hub).map do |ts|
            { id: ts.recording.id, project: HoursTargets.label(ts.recording.bucket), hours: ts.hours.to_f,
              nature: ts.billable ? (ts.beyond_package ? "beyond_package" : "billable") : "volunteer" }
          end
        } }
      end

      private

      def report
        @report ||= MyTimesheetsReport.new(
          Current.user, Current.hub,
          MyTimesheetsReport.range(Current.user, preset: params[:preset], from: params[:from], to: params[:to])
        )
      end
    end
  end
end
