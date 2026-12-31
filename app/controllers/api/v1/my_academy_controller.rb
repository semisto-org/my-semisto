module Api
  module V1
    # v2 : l'Academy en React (`/app/academy`), dans le hub courant.
    #
    # La garde est celle de la lentille v1 (`Academio::ActivitiesController`,
    # `InterfaceController` → `User#granted?("academio")`) : le scope `academio`
    # d'`Api::V1::Academio::BaseController`, soit le jeton ∩ le grant réel de la
    # personne DANS ce hub, relu à chaque requête. Sans lui : 403
    # `insufficient_scope`, et l'écran n'offre pas l'entrée.
    class MyAcademyController < Academio::BaseController
      # L'accueil « Activités » : la frise de dix mois à partir de `start`
      # (AAAA-MM, sinon le mois courant ; un mois illisible vaut le mois courant,
      # comme en v1), les sessions à venir puis passées, leur workflow, et
      # « Cette semaine ».
      def activities
        home = ::Academio::ActivitiesHome.new(user: Current.user, hub: Current.hub, start: requested_month)
        render json: AcademyActivitiesResource.new(home).serialize
      end

      private

      def requested_month
        Date.strptime(params[:start].to_s, "%Y-%m")
      rescue Date::Error
        nil
      end
    end
  end
end
