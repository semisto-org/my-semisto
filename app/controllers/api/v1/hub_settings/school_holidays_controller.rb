module Api
  module V1
    module HubSettings
      # v2 : les « Congés scolaires » du hub en React (`/app/school-holidays`),
      # jumeaux de `::HubSettings::SchoolHolidaysController` : même garde (admins
      # du hub courant), mêmes méthodes de modèle. On parle en PÉRIODES : on pose
      # début → fin + libellé (`TrainingHoliday.create_period!`), on retire la
      # période ENTIÈRE dont un jour fait partie (`#destroy_period!`).
      class SchoolHolidaysController < BaseController
        def index
          holidays = Current.hub.training_holidays.order(:date).to_a
          id_by_date = holidays.index_by(&:date).transform_values(&:id)
          periods = TrainingHoliday.ranges(holidays).map do |first, last, label|
            days = (last - first).to_i + 1
            { id: id_by_date[first], du: first.iso8601, au: last.iso8601, libelle: label, jours: days,
              jours_libelle: I18n.t("school_holidays.day_count", count: days) }
          end
          # À venir : la plus proche d'abord ; passées : la plus récente d'abord (comme l'écran v1).
          upcoming, past = periods.partition { |p| p[:au] >= Date.current.iso8601 }
          render json: {
            conges_scolaires: {
              a_venir: upcoming, passees: past.reverse,
              resume: periods.any? ? I18n.t("school_holidays.summary", periods: I18n.t("school_holidays.period_count", count: periods.size),
                                                                        days: I18n.t("school_holidays.day_count", count: holidays.size)) : nil,
              liens: { parametres: "/app/hub/settings" }
            }
          }
        end

        def create
          count = TrainingHoliday.create_period!(hub: Current.hub, starts_on: date_param(:starts_on), ends_on: date_param(:ends_on), label: params[:label])
          render json: { created_count: count }, status: :created
        rescue TrainingHoliday::InvalidPeriod, Date::Error
          render_error("invalid_range", :unprocessable_content)
        end

        def destroy
          count = Current.hub.training_holidays.find(params[:id]).destroy_period!
          render json: { deleted_count: count }
        end

        private

        def date_param(key) = params[key].presence&.to_date
      end
    end
  end
end
