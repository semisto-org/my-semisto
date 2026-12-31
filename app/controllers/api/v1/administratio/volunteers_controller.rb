module Api
  module V1
    module Administratio
      # Audit comptable (priorité 8) — la liste nominative annuelle des
      # défraiements, comme l'écran Volontaires : le barème légal de l'année,
      # une ligne par personne, ses défraiements et les contrôles.
      class VolunteersController < BaseController
        # GET /administratio/volunteers[?year=&structure_id=]
        def index
          year = params[:year].presence&.to_i || Date.current.year
          structure = current_hub.structures.find(params[:structure_id]) if params[:structure_id].present?
          admin = current_hub.memberships.exists?(user_id: Current.user.id, role: "admin")
          list = YearlyVolunteering.new(current_hub, year, structure: structure,
                                                          claims: MileageClaim.visible_to(Current.user, current_hub),
                                                          allowances: admin ? current_hub.volunteer_allowances : current_hub.volunteer_allowances.where(user: Current.user))
          render json: { volunteers: { year: year, fee_scale: fee_scale(year), total_cents: list.total_cents,
                                       total_kilometers: list.total_kilometers.to_f, rows: list.rows.map { |row| row_json(row) } } }
        end

        private

        def fee_scale(year)
          flat_rate = VolunteeringScale.flat_rate(year)
          {
            car_km_eur: VolunteeringScale.car_km&.to_f,
            car_km_period: VolunteeringScale.car_km_period,
            hub_rate_cents: current_hub.mileage_rate_cents,
            hub_rate_over_ceiling: VolunteeringScale.rate_above?(current_hub.mileage_rate_cents),
            flat_rate_day_eur: flat_rate&.dig(:day)&.to_f, flat_rate_year_eur: flat_rate&.dig(:an)&.to_f,
            flat_rate_year_special_eur: flat_rate&.dig(:an_majore)&.to_f, bike_eur: flat_rate&.dig(:bike)&.to_f,
            max_cumulated_km: VolunteeringScale::MAX_RUNNING_KM
          }
        end

        def row_json(row)
          {
            name: row.name, email: row.email, kilometers: row.kilometers.to_f, amount_cents: row.amount_cents,
            over_rate: row.over_rate?, over_km: row.over_km?,
            payments: row.payments.map do |p|
              { date: p.date, regime: p.regime, reference: p.reference, kilometers: p.kilometers.to_f,
                rate_cents: p.rate_cents, amount_cents: p.amount_cents, over_rate: p.over_rate }
            end
          }
        end
      end
    end
  end
end
