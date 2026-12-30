module Api
  module V1
    module HubSettings
      # #807 — les PROJETS à la corbeille du hub, et les remettre en service.
      #
      # Un projet n'est pas un recording : un CONTENU jeté se restaure par la
      # spine (`POST /recordings/{id}/restore`). Les projets n'ont que cet écran-ci, et
      # donc que cette porte-ci. `Project#restore!` rend le statut ET efface
      # `trashed_at`, ce qui le sort de la file de purge du même geste.
      class TrashController < BaseController
        PER_PAGE = 200

        def projects
          projects = current_hub.projects.trashed.order(trashed_at: :desc, id: :desc).limit(PER_PAGE)
          render json: { projects: projects.map { |p|
            { id: p.id, name: p.name, kind: p.kind, is_template: p.is_template,
              trashed_at: p.trashed_at, purgeable: p.purgeable? }
          } }
        end

        def restore_project
          project = current_hub.projects.trashed.find(params[:id])
          project.restore!
          render json: { project: { id: project.id, name: project.name, status: project.status } }
        end
      end
    end
  end
end
