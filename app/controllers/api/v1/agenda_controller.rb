module Api
  module V1
    # v2 : l'Agenda de la couche perso, tous hubs fusionnés (`AgendaPersonnel`).
    # `debut` et `fin` (AAAA-MM-JJ) bornent la période, 62 jours au plus ;
    # `scope` = « tout » (tout Semisto) ou « moi » (je participe ou j'organise).
    class AgendaController < BaseController
      def index
        return render_error("invalid_range", :unprocessable_entity) if %i[debut fin].any? { params[_1].present? && date(params[_1]).nil? }

        debut = date(params[:debut]) || Date.current.beginning_of_week(:monday)
        fin = date(params[:fin]) || (debut + 6)
        return render_error("invalid_range", :unprocessable_entity) if fin < debut

        render json: { agenda: AgendaPersonnel.new(Current.user, debut: debut, fin: fin, scope: params[:scope].to_s).as_json }
      end

      private

      def date(valeur)
        jour = Date.iso8601(valeur.to_s) if valeur.present?
        jour if jour && (1900..2200).cover?(jour.year) # une année absurde n'atteint pas la base
      rescue Date::Error
        nil
      end
    end
  end
end
