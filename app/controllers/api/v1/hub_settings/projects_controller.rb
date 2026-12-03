module Api
  module V1
    module HubSettings
      # C6 (partie B) : les gestes de « Projets du hub », le jumeau API de
      # `::HubSettings::ProjectsController` (v1). Mêmes règles, mêmes méthodes de
      # modèle : les réglages en un geste (accès, suivi du temps, mise en avant,
      # veille de Nova), archiver (`Project#archive!`, qui refuse le QG et le
      # Builder) et désarchiver (`Project#restore!`). Jamais un modèle ; tout se
      # cherche dans `current_hub`, un projet d'un autre hub est un 404.
      class ProjectsController < BaseController
        TOGGLES = ::HubSettings::ProjectsController::TOGGLES

        def update
          project = actifs.find(params[:id])
          attrs = attrs(:project, *TOGGLES)
          return render_error("nothing_to_update", :unprocessable_content, allowed: TOGGLES) if attrs.empty?

          # Le QG a déjà son bandeau d'accueil : la mise en avant ne lui sert à rien.
          return render_error("hq_protected", :unprocessable_content) if project.hq? && attrs.key?(:featured)

          project.update!(attrs)
          render json: { project: project_json(project) }
        end

        def archive
          project = actifs.find(params[:id])
          project.archive!
          render json: { project: project_json(project) }
        rescue Project::HqProtege
          render_error("hq_protected", :unprocessable_content)
        rescue Project::BuilderProtege
          render_error("builder_protected", :unprocessable_content)
        end

        def unarchive
          project = current_hub.projects.where(status: "archived", is_template: false).find(params[:id])
          project.restore!
          render json: { project: project_json(project) }
        end

        private

        def actifs = current_hub.projects.active.where(is_template: false)

        def project_json(project)
          { id: project.id, name: project.name, status: project.status, access: project.access,
            time_tracking_enabled: project.time_tracking_enabled, featured: project.featured, nova_watch: project.nova_watch }
        end
      end
    end
  end
end
