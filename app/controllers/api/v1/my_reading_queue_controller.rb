module Api
  module V1
    # v2 : le bloc « À lire » de l'accueil des projets (`projects#index` en v1, diffusé en
    # Turbo), dans le hub courant (X-Hub-Id, sinon celui de la session). Les conversations et
    # les salons qui ont du nouveau pour MOI, selon `ReadingQueue` (la même mesure que la boule
    # de l'en-tête et les points de la Messagerie : rien n'est recompté ici).
    class MyReadingQueueController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        render json: { reading_queue: ReadingQueue.for(Current.user, Current.hub).as_json }
      end
    end
  end
end
