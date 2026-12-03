module Api
  module V1
    # v2: the folders of a project's « Docs & fichiers » vaults, resolved like
    # the other project pages (`ProjectHubResolution`): create (`vault_folders#
    # create`), rename and move (the v1 selection bar, `VaultBulk`). A folder
    # must live under a visible vault of the project (`CoffresDuProjet`); the
    # vault's root is the tool itself and is neither renamed nor moved here.
    #
    # A move goes where v1's bar sends it: a sibling folder, or one level up.
    # Every gesture needs write access (403 read_only_project).
    class MyProjectFoldersController < BaseController
      include ProjectHubResolution

      before_action -> { require_scope!(:projecto) }

      # « Dossier » in the « + Nouveau » menu.
      def create
        writable_folders do |coffres|
          parent = coffres.dossier!(params[:vault_id])
          title = params[:title].to_s.strip
          next render_error("title_required", :unprocessable_content, field: "title") if title.empty?

          folder = Recording.compose!(bucket: parent.bucket, creator: Current.user, parent: parent, recordable: Vault.new, title: title)
          render json: { folder: { id: folder.id, title: folder.title } }, status: :created
        end
      end

      # Rename (`VaultBulk#rename`, a selection of one).
      def update
        movable_folder do |folder, _coffres|
          title = params[:title].to_s.strip
          next render_error("title_required", :unprocessable_content, field: "title") if title.empty?

          VaultBulk.new(vault: folder.parent, actor: Current.user, scope: visible_recordings)
                   .call("rename", Recording.where(id: folder.id), title: title)
          render json: { folder: folder_json(folder.reload) }
        end
      end

      # Where this folder can go: its sibling folders, and the folder above its
      # own (when that is not the vault it already sits in).
      def destinations
        movable_folder do |folder, coffres|
          render json: { folder: folder_json(folder), destinations: destinations_of(folder, coffres).map { { id: _1.id, title: _1.title, plus_haut: _1.id == folder.parent.parent_id } } }
        end
      end

      # Move (`VaultBulk#move`) to one of `destinations`; anything else is 422
      # invalid_destination, never a silent no-op.
      def move
        movable_folder do |folder, coffres|
          target = destinations_of(folder, coffres).find { _1.id.to_s == params[:target_id].to_s }
          next render_error("invalid_destination", :unprocessable_content, field: "target_id") unless target

          moved = VaultBulk.new(vault: folder.parent, actor: Current.user, scope: visible_recordings)
                           .call("move", Recording.where(id: folder.id), target_folder_id: target.id)
          next render_error("not_movable", :unprocessable_content) unless moved == 1

          render json: { folder: folder_json(folder.reload) }
        end
      end

      private

      def writable_folders
        in_project_hub do |project, hub|
          next render_read_only_project unless project.writable_by?(Current.user)

          yield CoffresDuProjet.new(project, hub)
        end
      end

      def movable_folder
        writable_folders do |coffres|
          folder = coffres.dossier!(params[:id])
          next render_error("root_folder", :unprocessable_content) if coffres.racines.include?(folder)

          yield folder, coffres
        end
      end

      def destinations_of(folder, coffres)
        parent = folder.parent
        siblings = VaultOrdering.apply(parent.children.active.where(recordable_type: "Vault").where.not(id: folder.id)).to_a
        above = parent.parent if !coffres.racines.include?(parent) && parent.parent&.recordable_type == "Vault"
        [ above, *siblings ].compact
      end

      def folder_json(folder) = { id: folder.id, title: folder.title, parent_id: folder.parent_id }
    end
  end
end
