module Api
  module V1
    # v2 : « Utiliser un modèle de liste… » depuis l'onglet Tâches d'un projet
    # (`todolist_template_copies#new/create` en v1).
    #   · GET  …/todolist_templates : les modèles du hub du projet, avec leurs tâches ;
    #   · POST …/template_copies    : { template_id, anchor } dépose le modèle dans le
    #     todoset du projet (`TodolistTemplate#instantiate!`), les échéances calées
    #     sur la date d'ancrage (une date illisible retombe sur aujourd'hui, comme en v1).
    class MyProjectTemplateCopiesController < BaseController
      before_action :resoudre_le_projet

      def index
        modeles = Current.hub.todolist_templates.ordered.includes(:items)
        render json: {
          projet: { id: @projet.id, name: @projet.name, hub_id: @projet.hub_id },
          todoset: { id: @todoset.id, title: @todoset.title },
          todolist_templates: modeles.map do |m|
            { id: m.id, name: m.name, tasks: m.items.size, items: m.items.first(5).map { |i| { title: i.title, offset: i.due_offset_days.nil? ? nil : i.to_line.rpartition("|").last.strip } } }
          end,
          can_manage: Current.user.memberships.find_by(hub_id: Current.hub.id)&.admin? || false,
          read_only: @projet.read_only_for?(Current.user)
        }
      end

      def create
        return render_read_only_project if @projet.read_only_for?(Current.user)
        return render_error("impersonation_refused", :forbidden, message: I18n.t("missions.impersonation_refused")) if Current.impersonation

        modele = Current.hub.todolist_templates.find(params.require(:template_id))
        liste = modele.instantiate!(todoset: @todoset, actor: Current.user, anchor: ancrage(params[:anchor]))
        render json: { liste: { id: liste.id, title: liste.title, tasks: liste.children.count } }, status: :created
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      private

      def resoudre_le_projet
        @projet = TachesDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = @projet.hub
        require_scope!(:projecto)
        return if performed?

        @todoset = TachesDuProjet.new(Current.user, @projet).todoset
        render_not_found unless @todoset
      end

      def ancrage(valeur)
        Date.parse(valeur.to_s)
      rescue ArgumentError, TypeError
        Date.current
      end
    end
  end
end
