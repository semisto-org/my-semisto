module Api
  module V1
    # v2 : « Utiliser un modèle de liste… » depuis l'onglet Tâches d'un projet
    # (`todolist_template_copies#new/create` en v1).
    #   · GET  …/todolist_templates : les modèles du hub du projet, avec leurs tâches ;
    #   · POST …/template_copies    : { template_id, anchor } dépose le modèle dans le
    #     todoset du projet (`TodolistTemplate#instantiate!`), les échéances calées
    #     sur la date d'ancrage (une date illisible retombe sur aujourd'hui, comme en v1).
    class MyProjectTemplateCopiesController < BaseController
      before_action :resolve_project

      def index
        templates = Current.hub.todolist_templates.ordered.includes(:items)
        render json: {
          project: { id: @project.id, name: @project.name, hub_id: @project.hub_id },
          todoset: { id: @todoset.id, title: @todoset.title },
          todolist_templates: templates.map do |m|
            { id: m.id, name: m.name, tasks: m.items.size, items: m.items.first(5).map { |i| { title: i.title, offset: i.due_offset_days.nil? ? nil : i.to_line.rpartition("|").last.strip } } }
          end,
          can_manage: Current.user.memberships.find_by(hub_id: Current.hub.id)&.admin? || false,
          read_only: @project.read_only_for?(Current.user)
        }
      end

      def create
        return render_read_only_project if @project.read_only_for?(Current.user)
        return render_error("impersonation_refused", :forbidden, message: I18n.t("missions.impersonation_refused")) if Current.impersonation

        template = Current.hub.todolist_templates.find(params.require(:template_id))
        list = template.instantiate!(todoset: @todoset, actor: Current.user, anchor: anchoring(params[:anchor]))
        render json: { list: { id: list.id, title: list.title, tasks: list.children.count } }, status: :created
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      private

      def resolve_project
        @project = ProjectTasks.find(Current.user, params[:project_id]) or return render_not_found
        Current.hub = @project.hub
        require_scope!(:projecto)
        return if performed?

        @todoset = ProjectTasks.new(Current.user, @project).todoset
        render_not_found unless @todoset
      end

      def anchoring(value)
        Date.parse(value.to_s)
      rescue ArgumentError, TypeError
        Date.current
      end
    end
  end
end
