module Api
  module V1
    module Projects
      # Parité interface ↔ API — LES GESTES D'UN PROJET qui n'avaient qu'une
      # porte d'écran (`ProjectsController`). Chacun appelle la méthode de modèle
      # de l'écran, et rend le PROJET (sauf le retrait à la corbeille, qui le fait
      # disparaître de toute lecture) :
      #
      #   · `star` / `unstar`     — l'épingle personnelle de l'accueil
      #                             (`ProjectMembership.etoiler!`) ;
      #   · `filing`              — ranger dans un dossier du hub, ou en sortir ;
      #   · `trash`               — à la corbeille du hub (#807) : ADMIN seulement,
      #                             jamais le QG (#904) ni le projet du Builder ;
      #   · `save_as_template`    — COPIER en modèle (#809), l'original ne bouge pas ;
      #   · `remove_icon`         — retirer l'image du projet (ISC-596) ;
      #   · `chat`                — allumer ou éteindre le Chat du projet (bouton « Chat » de la barre) ;
      #   · `merge`               — verser tout le projet dans un autre puis
      #                             l'archiver (`ProjectMerge`) : ADMIN seulement ;
      #   · `from_template`       — instancier un modèle du hub.
      #
      # La porte est celle de l'écran : `accessible_projects` (membre, `all_access`,
      # admin du hub) — un projet `invite_only` dont on n'est pas membre, ou d'un
      # autre hub, est un 404.
      class GesturesController < BaseController
        before_action -> { require_scope!(:projecto) }
        before_action :set_project, except: :from_template
        # C0: copying as a template and the icon are settings, like on the
        # screen (`ProjectsController#require_manageable_project`). Filing stays
        # the home page's drag and drop, open to any reader as before.
        before_action :require_manageable_project, only: %i[save_as_template remove_icon chat]

        def star
          ProjectMembership.etoiler!(project: @project, user: Current.user, starred: true)
          render_project
        end

        def unstar
          ProjectMembership.etoiler!(project: @project, user: Current.user, starred: false)
          render_project
        end

        # #824 — le dossier est cherché DANS le hub courant : un id forgé vers le
        # dossier d'un autre hub est un 404, jamais un rangement hors tenant. Un
        # `folder_id` vide (ou absent) sort le projet de son dossier.
        def filing
          folder_id = params[:folder_id].presence
          @project.update!(folder: folder_id ? Current.hub.folders.find(folder_id) : nil)
          render_project
        end

        # #807 — jeter un projet emporte tout ce qu'il contient hors de la vue de
        # toute l'équipe : un geste d'ADMIN du hub, comme à l'écran. Il reste
        # restaurable depuis l'Adminland. La garde « jamais le QG / le Builder »
        # vit au modèle (`Project#trash!`) ; on la nomme ici.
        def trash
          require_api_admin!
          return if performed?

          @project.trash!
          head :no_content
        rescue Project::HqProtege
          render_error("hq_protected", :unprocessable_content)
        rescue Project::BuilderProtege
          render_error("builder_protected", :unprocessable_content)
        end

        # 2026-10-28 — fusionner un projet en double. `dry_run` joue toute la
        # fusion puis l'annule : c'est l'inventaire qu'on lit avant d'agir.
        def merge
          require_api_admin!
          return if performed?

          target = accessible_projects.find(params.require(:target_project_id))
          result = ProjectMerge.new(source: @project, target: target, actor: Current.user,
                                    archive: params[:archive].to_s != "false")
                               .call(dry_run: ActiveModel::Type::Boolean.new.cast(params[:dry_run]) || false)
          render json: result.as_json
        rescue Project::HqProtege
          render_error("hq_protected", :unprocessable_content)
        rescue Project::BuilderProtege
          render_error("builder_protected", :unprocessable_content)
        rescue ProjectMerge::Error => e
          render_error(e.message.split(":").first, :unprocessable_content)
        end

        def save_as_template
          return render_error("hq_protected", :unprocessable_content) if @project.hq?

          modele = Project.create_from_template(@project, hub: Current.hub,
                                                          name: I18n.t("ui.template_copy_name", name: @project.name),
                                                          creator: Current.user)
          modele.update!(is_template: true)
          render json: ProjectResource.new(modele.reload).serialize, status: :created
        end

        # Le bouton « Chat » de la barre du projet (`Projects::ChatsController#update` en v1) : `enabled`
        # allume (ou crée « Général ») ou éteint tous les salons, rien n'est détruit. Un réglage du
        # projet : admins du projet et du hub. Un hub qui n'offre pas le Chat répond 403.
        def chat
          return render_error("chat_not_offered", :forbidden) unless Tool.hub_offers?("campfire", Current.hub)

          if ActiveModel::Type::Boolean.new.cast(params[:enabled])
            @project.enable_chat!(creator: Current.user)
          else
            @project.disable_chat!
          end
          render_project
        end

        def remove_icon
          @project.icon.purge
          render_project
        end

        # Le modèle est cherché parmi les MODÈLES actifs du hub — ceux que l'écran
        # « Nouveau projet » propose. Le projet neuf est rendu sous 201.
        # `template_id` n'est qu'un identifiant (texte ou entier) : un tableau ou
        # un objet ne cherche rien, il répond 404 comme un modèle absent. `name`
        # n'est qu'un texte : un objet n'est jamais enregistré comme nom.
        def from_template
          template_id = params[:template_id]
          template = hub_projects.active.where(is_template: true).find_by(id: template_id) if template_id.is_a?(String) || template_id.is_a?(Integer)
          return render_not_found unless template
          return render_error("invalid", :unprocessable_content, field: "name") unless params[:name].nil? || params[:name].is_a?(String)

          project = Project.create_from_template(template, hub: Current.hub,
                                                           name: params[:name].presence || "#{template.name} (copie)",
                                                           creator: Current.user)
          render json: ProjectResource.new(project.reload).serialize, status: :created
        rescue Project::HqProtege
          render_error("hq_protected", :unprocessable_content)
        end

        private

        def set_project
          return if performed?

          @project = accessible_projects.find(params[:project_id])
        end

        def render_project
          render json: ProjectResource.new(@project.reload).serialize
        end

        def require_manageable_project
          render_error("project_admins_only", :forbidden) unless @project.manageable_by?(Current.user)
        end
      end
    end
  end
end
