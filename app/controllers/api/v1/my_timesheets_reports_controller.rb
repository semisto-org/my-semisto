module Api
  module V1
    # v2 : « Mes heures » en lecture (`MyTimesheetsReport`) : la plage, la part
    # facturée, le résumé par projet et mes lignes, calculés par la même requête
    # que l'écran v1 (`Reports::TimesheetQuery`, moi, le hub courant, #112).
    # GET /my/timesheets/report?preset=month|quarter|year|all ou from=&to=.
    class MyTimesheetsReportsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        range = MyTimesheetsReport.range(Current.user, preset: params[:preset], from: params[:from], to: params[:to])
        render json: { my_timesheets: MyTimesheetsReport.new(Current.user, Current.hub, range).as_json }
      end
    end
  end
end
