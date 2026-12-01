module Api
  module V1
    # ISC-1569 — les « Liens utiles » d'un type de réunion, en écriture par
    # l'API. Le miroir exact de l'écran des Réglages du hub : même modèle, mêmes
    # adresses refusées (422), même garde — ADMINS du hub seulement (403
    # forbidden), puisque la liste s'affiche sur la fiche de toutes les réunions
    # du type. La lecture, elle, voyage avec le type (`/meeting_types`, `links`).
    #
    # Le type est cherché dans le hub du jeton, le lien dans CE type : un id d'un
    # autre hub est un 404.
    class MeetingTypeLinksController < BaseController
      before_action { require_scope!(:projecto) }
      before_action :require_api_admin!
      before_action :set_type
      before_action :set_link, only: %i[update destroy move]

      def self.serialize(link, request_host = nil)
        { id: link.id, label: link.label, url: link.url, position: link.position,
          internal: link.internal?(request_host) }
      end

      def create
        link = @type.links.create!(link_params)
        render json: { link: self.class.serialize(link, request.host) }, status: :created
      end

      def update
        @link.update!(link_params)
        render json: { link: self.class.serialize(@link, request.host) }
      end

      def destroy
        @link.destroy!
        head :no_content
      end

      # Monter ou descendre d'un cran. Au bout de la liste, rien ne bouge et la
      # réponse le dit (`moved: false`) plutôt que d'échouer.
      def move
        direction = params.require(:direction).to_s
        return render_error("invalid_direction", :unprocessable_entity) unless %w[up down].include?(direction)

        moved = @link.move!(direction)
        render json: { moved: moved, links: @type.links.reload.map { |l| self.class.serialize(l, request.host) } }
      end

      private

      def set_type
        @type = current_hub.meeting_types.find(params[:meeting_type_id])
      end

      def set_link
        @link = @type.links.find(params[:id])
      end

      def link_params
        # `{ "link": { … } }`, ou les clés à plat (Rails les enveloppe alors
        # sous `meeting_type_link`).
        (params[:link] || params[:meeting_type_link] || params.require(:link)).permit(:label, :url)
      end
    end
  end
end
