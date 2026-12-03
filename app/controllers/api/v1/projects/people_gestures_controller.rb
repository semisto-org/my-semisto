module Api
  module V1
    module Projects
      # Parité interface ↔ API — L'ÉCRAN « PERSONNES » D'UN PROJET (#52), par
      # jeton. Jumeau de `Projects::PeopleController` et de
      # `Projects::GroupsController` :
      #
      #   · `invite`        — inviter des gens du hub (`user_ids`) et/ou par
      #                       e-mail (`emails`) : `ProjectInvitation`, le même
      #                       service que l'écran (compte créé au besoin, membre
      #                       du hub avec le rôle choisi, mail d'invitation) ;
      #   · `role`          — le rôle HUB (admin/membre) d'une personne du
      #                       projet ; le dernier admin est gardé au modèle ;
      #   · `notifications` — couper / rallumer SES notifications pour ce projet ;
      #   · `create_group`  — créer un groupe du hub depuis l'écran du projet.
      #
      # `invite`, `role` et `create_group` sont des gestes d'ADMIN du hub, comme
      # à l'écran (`require_manage!`). La porte du projet est `accessible_projects`.
      class PeopleGesturesController < BaseController
        before_action -> { require_scope!(:projecto) }
        before_action :set_project
        before_action :require_api_admin!, only: %i[invite role create_group]

        def invite
          ids = Array(params[:user_ids]).map(&:to_s).reject(&:blank?).uniq
          emails = Array(params[:emails]).map { |e| e.to_s.strip.downcase }.reject(&:blank?).uniq
          return render_error("invitees_required", :unprocessable_content) if ids.empty? && emails.empty?

          resultat = ProjectInvitation.new(project: @project, hub: Current.hub, inviter: Current.user,
                                           role: params[:role].to_s).call(user_ids: ids, emails: emails)
          render json: { added: resultat.added.map(&:id), failed: resultat.failed },
                 status: resultat.added.any? ? :created : :ok
        end

        # `:user_id` est l'id de la PERSONNE (l'écran passe l'id de sa Membership,
        # qui ne sort pas de l'API). Elle doit être du projet ET du hub.
        def role
          return render_error("not_a_member", :not_found) unless @project.member_ids.include?(params[:user_id].to_i)

          membership = Current.hub.memberships.find_by!(user_id: params[:user_id])
          role = Membership::ROLES.include?(params[:role].to_s) ? params[:role].to_s : "member"
          unless membership.update(role: role)
            # Le dernier admin du hub ne redevient pas membre (garde du modèle).
            return render_error("last_admin", :unprocessable_content) if membership.dernier_admin_refuse?

            return render_error("invalid", :unprocessable_content, messages: membership.errors.full_messages)
          end

          render json: { user_id: membership.user_id, role: membership.role }
        end

        # L'écran BASCULE ; l'API pose une valeur (`notify: true|false`), et
        # bascule si elle est absente — un client qui rejoue sa requête ne doit
        # pas défaire ce qu'il vient de faire.
        def notifications
          pm = @project.project_memberships.find_by(user: Current.user)
          return render_error("not_a_member", :unprocessable_content) unless pm

          voulu = params.key?(:notify) ? ActiveModel::Type::Boolean.new.cast(params[:notify]) : !pm.notify
          pm.update!(notify: voulu)
          render json: { project_id: @project.id, notify: pm.notify }
        end

        def create_group
          group = Current.hub.groups.create!(name: params.require(:name))
          render json: { id: group.id, name: group.name }, status: :created
        end

        private

        def set_project
          return if performed?

          @project = accessible_projects.find(params[:project_id])
        end
      end
    end
  end
end
