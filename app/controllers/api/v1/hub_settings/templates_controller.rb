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

        before_action :set_template, only: %i[show update destroy duplicate archive restore]

        def index
          status = params[:status].presence || "active"
          return render_error("invalid_status", :unprocessable_content, allowed: STATUSES) unless STATUSES.include?(status)

          render json: { templates: hub_templates.where(status: status).order(:name).map { |t| template_json(t) } }
        end

        # GET /hub_settings/templates/{id} : la page d'un modèle (admins du hub, comme
        # tout ce contrôleur) : son nom, sa description, ses outils et, pour l'outil
        # To-dos, ses listes et leurs tâches. Cherché dans les modèles du hub : un
        # projet ordinaire ou le modèle d'un autre hub est un 404. Un modèle n'apparaît
        # toujours pas parmi les projets (listes, recherche, Mes tâches) : cette porte
        # est la seule qui le sert, et elle ne sert que lui.
        def show
          render json: { template: template_json(@template).merge(detail_json(@template)) }
        end

        def create
          template = Project.create_template!(hub: current_hub, name: params[:name], creator: Current.user)
          render json: { template: template_json(template) }, status: :created
        end

        def update
          unless params.key?(:name) || params.key?(:description)
            return render_error("name_or_description_required", :unprocessable_content)
          end

          require_readable_body!("description_not_editable", "description", params.key?(:description), @template.description)
          attributes = {}
          attributes[:name] = params[:name].to_s.strip.presence || @template.name if params.key?(:name)
          if params.key?(:description)
            text = params[:description].to_s
            # La description garde ses fichiers joints, comme celle d'un projet.
            attributes[:description] = text.present? ? RichBodyWithAttachments.resolve(text, user: Current.user, hub: Current.hub,
                                                                                    existants: RichBodyWithAttachments.sgids_of(@template.description)) : ""
          end
          @template.update!(attributes)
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

        MAX_LISTS = 100
        TASKS_MAX = 300

        # Le corps de la page d'un modèle : description (rendue et source de l'éditeur),
        # outils avec leur racine, listes du premier outil To-dos et leurs tâches.
        def detail_json(template)
          editable = RichEditor.readable_back_with_attachments?(template.description)
          todoset = template.tools.find_by(kind: "todoset")&.root_recording
          {
            description_html: ActionController::Base.helpers.sanitize(template.description&.body&.to_html.to_s),
            description_editable: editable,
            description_source_html: (RichBodyWithAttachments.source_html(template.description) if editable),
            todoset_id: todoset&.id,
            listes: todoset ? lists_json(todoset) : []
          }
        end

        def lists_json(todoset)
          lists = todoset.children.active.where(recordable_type: "Todolist").order(:position, :id).limit(MAX_LISTS).to_a
          tasks = Recording.active.where(parent_id: lists.map(&:id), recordable_type: "Todo")
                            .order(:position, :id).limit(TASKS_MAX).to_a.group_by(&:parent_id)
          lists.map do |l|
            { id: l.id, title: l.title, todos: (tasks[l.id] || []).map { |t| { id: t.id, title: t.title } } }
          end
        end

        def template_json(template)
          { id: template.id, name: template.name, status: template.status,
            tools: template.tools.map { |t| { kind: t.kind, name: t.name } } }
        end
      end
    end
  end
end
