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
    # Les plafonds légaux (`BaremeVolontariat`) sont tenus par le modèle
    # (`VolunteerAllowance#within_bareme`), comme en v1 : ce qui en sort est
    # refusé, jamais enregistré avec un avertissement.
    class MyAdministratifVolontairesController < Administratio::BaseController
      include ::Administratio::EcranV2

      before_action :require_api_admin!, only: %i[creer_forfait retirer_forfait]

      def index
        structure = structure_demandee
        annee = annee_regardee
        render json: { administratif_volontaires: cadre(structure, annee).merge(vue(structure, annee).as_json) }
      end

      def personne
        fiche = vue(structure_demandee, annee_regardee).fiche(params[:key])
        return render_error("not_found", :not_found) unless fiche
        render json: { volontaire: fiche }
      end

      def creer_forfait
        attrs = params.permit(:user_id, :volunteer_name, :volunteer_email, :on, :days, :amount_euros, :special_category, :purpose, :structure_id).to_h
        attrs["user_id"] = current_hub.users.find(attrs["user_id"]).id if attrs["user_id"].present?
        attrs["structure_id"] = current_hub.structures.find(attrs["structure_id"]).id if attrs["structure_id"].present?
        attrs["volunteer_name"] = attrs["volunteer_name"].to_s.strip.presence if attrs.key?("volunteer_name")
        attrs["volunteer_email"] = attrs["volunteer_email"].to_s.strip.downcase.presence if attrs.key?("volunteer_email")
        attrs["purpose"] = attrs["purpose"].to_s.strip.presence if attrs.key?("purpose")
        forfait = current_hub.volunteer_allowances.new(attrs.merge("created_by" => Current.user))
        if forfait.save
          render json: { forfait: { id: forfait.id, cle: forfait.person_key, annee: forfait.on.year },
                         message: I18n.t("administratio.volunteers.allowance.created") }, status: :created
        else
          render_error(code_de_refus(forfait, "invalid"), :unprocessable_content, messages: forfait.errors.full_messages,
                                                                                  champs: forfait.errors.to_hash(true).transform_keys(&:to_s))
        end
      end

      def retirer_forfait
        forfait = current_hub.volunteer_allowances.find(params[:id])
        if forfait.destroy
          render json: { message: I18n.t("administratio.volunteers.allowance.deleted") }
        else
          render_error(code_de_refus(forfait, "allowance_paid"), :unprocessable_content, messages: forfait.errors.full_messages)
        end
      end

      private

      def vue(structure, annee)
        ::Administratio::VolontairesVue.new(hub: current_hub, user: Current.user, structure: structure, annee: annee)
      end

      # L'année de la liste : l'exercice choisi (les plafonds sont annuels, par
      # année civile), l'année en cours pour « tous », comme la v1.
      def annee_regardee = exercice_demande || Date.current.year

      # `fiscal_year_closed` quand l'exercice de la date est clôturé, sinon le code du geste.
      def code_de_refus(forfait, defaut)
        forfait.errors.details[:base].any? { |d| d[:error] == :fiscal_year_closed } ? "fiscal_year_closed" : defaut
      end
    end
  end
end
