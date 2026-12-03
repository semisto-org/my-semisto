module Api
  module V1
    module HubSettings
      # #111 / #133 — les MODÈLES DE PROJET du hub par l'API : les lister, en
      # créer (`Project.create_template!`), les renommer, les dupliquer
      # (`Project#duplicate_template!`), les archiver et les restaurer
      # (`Project#archive!` / `#restore!`) — les mêmes méthodes que l'écran.
      #
      # La MISE À LA CORBEILLE d'un modèle n'est pas ici : un modèle est un
      # projet, et la corbeille d'un projet reste un geste d'écran, avec sa
      # confirmation (décision écrite dans `Api::V1::ProjectsController`). Une
      # API qui sait jeter en masse est une API qui jettera en masse.
      #
      # Instancier un projet DEPUIS un modèle, ce n'est pas ici non plus : c'est
      # créer un projet (`POST /projects`).
      class TemplatesController < BaseController
        STATUSES = %w[active archived].freeze

        before_action :set_template, only: %i[update destroy duplicate archive restore]

        def index
          status = params[:status].presence || "active"
          return render_error("invalid_status", :unprocessable_content, allowed: STATUSES) unless STATUSES.include?(status)

          render json: { templates: hub_templates.where(status: status).order(:name).map { |t| template_json(t) } }
        end

        def create
          template = Project.create_template!(hub: current_hub, name: params[:name], creator: Current.user)
          render json: { template: template_json(template) }, status: :created
        end

        def update
          @template.update!(name: params.require(:name).to_s.strip.presence || @template.name)
          render json: { template: template_json(@template) }
        end

        def duplicate
          copy = @template.duplicate_template!(creator: Current.user)
          render json: { template: template_json(copy) }, status: :created
        end

        def archive
          @template.archive!
          render json: { template: template_json(@template) }
        end

        def restore
          @template.restore!
          render json: { template: template_json(@template) }
        end

        # Mettre un modèle à la corbeille, comme l'écran v1 (`Project#trash!`) :
        # il reste restaurable depuis la corbeille du hub.
        def destroy
          @template.trash!
          head :no_content
        end

        private

        def hub_templates = current_hub.projects.where(is_template: true)

        # Scopé au hub courant : impossible de piloter le modèle d'un autre hub.
        def set_template
          @template = hub_templates.find(params[:id])
        end

        def template_json(template)
          { id: template.id, name: template.name, status: template.status,
            tools: template.tools.map { |t| { kind: t.kind, name: t.name } } }
        end
      end
    end
  end
end
