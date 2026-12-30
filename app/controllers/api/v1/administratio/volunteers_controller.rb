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
          list = VolontariatAnnuel.new(current_hub, year, structure: structure,
                                                          claims: MileageClaim.visible_to(Current.user, current_hub),
                                                          allowances: admin ? current_hub.volunteer_allowances : current_hub.volunteer_allowances.where(user: Current.user))
          render json: { volunteers: { year: year, bareme: bareme(year), total_cents: list.total_cents,
                                       total_kilometers: list.total_kilometers.to_f, rows: list.rows.map { |row| row_json(row) } } }
        end

        private

        def bareme(year)
          flat_rate = BaremeVolontariat.forfait(year)
          {
            km_voiture_eur: BaremeVolontariat.km_voiture&.to_f,
            km_voiture_period: BaremeVolontariat.km_voiture_periode,
            hub_rate_cents: current_hub.mileage_rate_cents,
            hub_rate_over_ceiling: BaremeVolontariat.tarif_au_dessus?(current_hub.mileage_rate_cents),
            forfait_day_eur: flat_rate&.dig(:jour)&.to_f, forfait_year_eur: flat_rate&.dig(:an)&.to_f,
            forfait_year_special_eur: flat_rate&.dig(:an_majore)&.to_f, velo_eur: flat_rate&.dig(:velo)&.to_f,
            km_cumul_max: BaremeVolontariat::KM_CUMUL_MAX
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
