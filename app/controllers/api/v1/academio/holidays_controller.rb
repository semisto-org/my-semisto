module Api
  module V1
    module Academio
      # Parité interface ↔ API (2026-10-05) — les JOURS SANS FORMATION du hub,
      # jumeaux de `::Academio::HolidaysController`.
      #
      # Comme l'écran, l'API parle en PÉRIODES : on pose une plage début→fin (une
      # ligne par jour, `TrainingHoliday.create_period!`), on retire la période
      # ENTIÈRE dont un jour fait partie (`TrainingHoliday#destroy_period!`). Le
      # stockage reste un jour par ligne ; l'index rend les deux lectures — les
      # jours (et leurs ids, de quoi supprimer) et les périodes recomposées.
      class HolidaysController < BaseController
        def index
          holidays = Current.hub.training_holidays.order(:date).to_a
          id_by_date = holidays.index_by(&:date).transform_values(&:id)
          render json: {
            holidays: holidays.map { |h| { id: h.id, date: h.date, label: h.label } },
            periods: TrainingHoliday.ranges(holidays).map { |first, last, label|
              { id: id_by_date[first], starts_on: first, ends_on: last, label: label }
            }
          }
        end

        def create
          count = TrainingHoliday.create_period!(
            hub: Current.hub, starts_on: date_param(:starts_on), ends_on: date_param(:ends_on), label: params[:label]
          )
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
