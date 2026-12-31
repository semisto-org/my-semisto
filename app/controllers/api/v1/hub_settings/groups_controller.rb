module Api
  module V1
    module HubSettings
      # #874 — les GROUPES du hub par l'API, le miroir de `::HubSettings::GroupsController`.
      #
      # Les refus viennent du MODÈLE et sont traduits, jamais rejoués :
      #   • supprimer un groupe qui viderait un projet lié de tout humain →
      #     `Group#destroy` refuse (422 `group_protected`, avec le message) ;
      #   • sortir quelqu'un d'un groupe dans le même cas → `GroupMembership#destroy`
      #     refuse (422 `member_protected`).
      # L'ajout est un LOT (`Group#ajouter_membres!`) : pas de tout-ou-rien, les
      # ids qui ne sont pas des membres du hub reviennent NOMMÉS dans `unknown`.
      class GroupsController < BaseController
        before_action :set_group, only: %i[update destroy add_members remove_member]

        def index
          groups = current_hub.groups.order(:name).includes(:users, :projects)
          render json: { groups: groups.map { |g| group_json(g) } }
        end

        def create
          group = current_hub.groups.create!(name: group_params[:name])
          render json: { group: group_json(group) }, status: :created
        end

        def update
          @group.update!(group_params)
          render json: { group: group_json(@group) }
        end

        def destroy
          if @group.destroy
            head :no_content
          else
            render_error("group_protected", :unprocessable_content, messages: @group.errors.full_messages)
          end
        end

        def add_members
          batch = @group.ajouter_membres!(params.require(:user_ids))
          render json: { group: group_json(@group.reload), added: batch.trouves.map(&:id), unknown: batch.inconnus }
        end

        def remove_member
          link = @group.group_memberships.find_by(user_id: params[:user_id])
          return render_error("not_a_member", :not_found) if link.nil?
          unless link.destroy
            return render_error("member_protected", :unprocessable_content, messages: link.errors.full_messages)
          end

          head :no_content
        end

        private

        def set_group
          @group = current_hub.groups.find(params[:id])
        end

        def group_params = attrs(:group, :name)

        def group_json(group)
          { id: group.id, name: group.name, handle: group.handle,
            members: group.users.map { |u| user_json(u) },
            project_ids: group.projects.map(&:id) }
        end
      end
    end
  end
end
