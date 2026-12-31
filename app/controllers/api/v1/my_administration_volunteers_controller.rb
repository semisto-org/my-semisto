module Api
  module V1
    # v2 : les Volontaires d'Administratif (A19), pour l'écran React
    # `/app/administration/volunteers`, jumeau de `Administratio::VolunteersController`
    # et `Administratio::VolunteerAllowancesController`.
    #
    #   GET    /my/administration/volunteers?structure_id=&fiscal_year=      la liste nominative de l'année
    #   GET    /my/administration/volunteers/person?key=&…               une personne, pour le tiroir
    #   POST   /my/administration/volunteers/allowances                      enregistrer un défraiement forfaitaire
    #   DELETE /my/administration/volunteers/allowances/:id                  le retirer, tant qu'il n'est ni payé ni rapproché
    #
    # LA GARDE EST CELLE DE LA v1 : le scope `administratio` croisé avec le
    # grant du hub ; un admin voit toute la liste, un membre sa seule ligne ;
    # enregistrer et retirer un forfait sont réservés aux admins du hub. Rien
    # hors du hub courant (membre, structure ou forfait d'un autre hub : 404).
    #
    # Les plafonds légaux (`VolunteeringScale`) sont tenus par le modèle
    # (`VolunteerAllowance#within_scale`), comme en v1 : ce qui en sort est
    # refusé, jamais enregistré avec un avertissement.
    class MyAdministrationVolunteersController < Administratio::BaseController
      include ::Administratio::ScreenV2

      before_action :require_api_admin!, only: %i[create_flat_rate remove_flat_rate]

      def index
        structure = requested_structure
        year = viewed_year
        render json: { administration_volunteers: framed(structure, year).merge(view(structure, year).as_json) }
      end

      def person
        record = view(requested_structure, viewed_year).record_sheet(params[:key])
        return render_error("not_found", :not_found) unless record
        render json: { volunteer: record }
      end

      def create_flat_rate
        attrs = params.permit(:user_id, :volunteer_name, :volunteer_email, :on, :days, :amount_euros, :special_category, :purpose, :structure_id).to_h
        attrs["user_id"] = current_hub.users.find(attrs["user_id"]).id if attrs["user_id"].present?
        attrs["structure_id"] = current_hub.structures.find(attrs["structure_id"]).id if attrs["structure_id"].present?
        attrs["volunteer_name"] = attrs["volunteer_name"].to_s.strip.presence if attrs.key?("volunteer_name")
        attrs["volunteer_email"] = attrs["volunteer_email"].to_s.strip.downcase.presence if attrs.key?("volunteer_email")
        attrs["purpose"] = attrs["purpose"].to_s.strip.presence if attrs.key?("purpose")
        flat_rate = current_hub.volunteer_allowances.new(attrs.merge("created_by" => Current.user))
        if flat_rate.save
          render json: { flat_rate: { id: flat_rate.id, key: flat_rate.person_key, year: flat_rate.on.year },
                         message: I18n.t("administratio.volunteers.allowance.created") }, status: :created
        else
          render_error(refusal_code(flat_rate, "invalid"), :unprocessable_content, messages: flat_rate.errors.full_messages,
                                                                                  fields: flat_rate.errors.to_hash(true).transform_keys(&:to_s))
        end
      end

      def remove_flat_rate
        flat_rate = current_hub.volunteer_allowances.find(params[:id])
        if flat_rate.destroy
          render json: { message: I18n.t("administratio.volunteers.allowance.deleted") }
        else
          render_error(refusal_code(flat_rate, "allowance_paid"), :unprocessable_content, messages: flat_rate.errors.full_messages)
        end
      end

      private

      def view(structure, year)
        ::Administratio::VolunteersView.new(hub: current_hub, user: Current.user, structure: structure, year: year)
      end

      # L'année de la liste : l'exercice choisi (les plafonds sont annuels, par
      # année civile), l'année en cours pour « tous », comme la v1.
      def viewed_year = requested_fiscal_year || Date.current.year

      # `fiscal_year_closed` quand l'exercice de la date est clôturé, sinon le code du geste.
      def refusal_code(flat_rate, default)
        flat_rate.errors.details[:base].any? { |d| d[:error] == :fiscal_year_closed } ? "fiscal_year_closed" : default
      end
    end
  end
end
