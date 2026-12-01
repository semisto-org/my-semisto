module Api
  module V1
    module HubSettings
      # Les MODÈLES DE LISTE du hub par l'API (leur « To-do List Templates »).
      #
      # Les tâches s'écrivent EN BLOC, une par ligne, avec leur décalage
      # d'échéance (« Planter | J+7 ») — `items` est ce texte, et c'est
      # `TodolistTemplate#replace_items_from_text!` qui le lit, comme pour
      # l'écran. Les lignes reviennent aussi sous cette forme (`lines`) : relire
      # puis renvoyer un modèle ne perd aucun décalage.
      #
      # Déposer un modèle dans un projet n'est pas ici : c'est un geste du
      # projet, pas un réglage du hub.
      class TodolistTemplatesController < BaseController
        before_action :set_template, only: %i[update destroy]

        def index
          templates = current_hub.todolist_templates.ordered.includes(:items)
          render json: { todolist_templates: templates.map { |t| template_json(t) } }
        end

        def create
          template = current_hub.todolist_templates.create!(
            name: template_params[:name], description: template_params[:description], creator: Current.user
          )
          template.replace_items_from_text!(params[:items]) if params[:items].is_a?(String)
          render json: { todolist_template: template_json(template.reload) }, status: :created
        end

        def update
          @template.update!(template_params)
          @template.replace_items_from_text!(params[:items]) if params[:items].is_a?(String)
          render json: { todolist_template: template_json(@template.reload) }
        end

        def destroy
          @template.destroy!
          head :no_content
        end

        private

        def set_template
          @template = current_hub.todolist_templates.find(params[:id])
        end

        def template_params = attrs(:todolist_template, :name, :description)

        def template_json(template)
          { id: template.id, name: template.name, description: template.description,
            items: template.items.map { |i| { id: i.id, title: i.title, due_offset_days: i.due_offset_days, position: i.position } },
            lines: template.items.map(&:to_line).join("\n") }
        end
      end
    end
  end
end
