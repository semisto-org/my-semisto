module Api
  module V1
    # v2 : l'Administratif en React (`/app/administratif`), dans le hub courant.
    #
    # La garde est celle de la lentille v1 (`Administratio::BaseController`,
    # `InterfaceController` → `User#granted?("administratio")`) : le scope
    # `administratio` d'`Api::V1::Administratio::BaseController`, soit le jeton ∩
    # le grant réel de la personne DANS ce hub, relu à chaque requête. Sans lui :
    # 403 `insufficient_scope`, et l'écran n'offre pas l'entrée.
    class MyAdministratifController < Administratio::BaseController
      # L'accueil : indicateurs, argent en suspens, « À traiter », échéances,
      # pièces récentes, et la coquille (barre, structures, exercices).
      def accueil
        vue = ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure_demandee,
                                              annee: exercice_demande, periode_cle: params[:periode])
        render json: { administratif_accueil: vue.as_json }
      end

      private

      # `structure_id` d'un AUTRE hub ne sélectionne rien (ISC-204) : « toutes ».
      def structure_demandee
        current_hub.structures.find_by(id: params[:structure_id]) if params[:structure_id].present?
      end

      # L'exercice : `exercice` (une année, ou « tous ») quand il est passé, sinon
      # celui que l'écran v1 retient en session pour ce hub, sinon l'année en
      # cours. Un choix fait ici est retenu de même (cookie de session), pour que
      # v1 et v2 restent sur le même exercice.
      def exercice_demande
        memoire = request.session[::Administratio::Exercice::SESSION]
        memoire = memoire.is_a?(Hash) ? memoire[current_hub.id.to_s] : nil
        choix = params[:exercice].presence
        if choix && (choix == ::Administratio::Exercice::TOUS || annee_valide(choix))
          retenir(choix) if @current_api_token.is_a?(SessionApiToken)
          memoire = choix
        end
        return nil if memoire == ::Administratio::Exercice::TOUS
        annee_valide(memoire) || Date.current.year
      end

      def retenir(choix)
        memoire = request.session[::Administratio::Exercice::SESSION]
        memoire = memoire.is_a?(Hash) ? memoire.dup : {}
        memoire[current_hub.id.to_s] = choix.to_s
        request.session[::Administratio::Exercice::SESSION] = memoire
      end

      def annee_valide(valeur)
        a = valeur.to_s.to_i
        a if a.between?(2000, 2100)
      end
    end
  end
end
