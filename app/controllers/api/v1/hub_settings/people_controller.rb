module Api
  module V1
    module HubSettings
      # « Personnes & rôles » par l'API — le miroir de `::HubSettings::PeopleController`.
      #
      # L'identifiant d'une personne est celui de son ADHÉSION au hub
      # (`membership_id`), comme à l'écran : chercher par `current_hub.memberships`
      # donne l'isolation gratuitement — une adhésion d'un autre hub est un 404.
      #
      #   POST   /hub_settings/people             → `HubInvitation#inviter!` (même
      #     compte créé, même langue de naissance, même e-mail d'invitation)
      #   PATCH  /hub_settings/people/{id}/role   → `Membership#changer_role!` (le
      #     dernier admin ne redevient pas membre : 422 `last_admin`)
      #   DELETE /hub_settings/people/{id}        → `Membership#leave!` (le dernier
      #     admin ne part pas : 422 `last_admin`)
      #   DELETE /hub_settings/people/{id}/avatar → retour aux initiales
      #
      # Pas ici : le lien de connexion (une porte d'authentification), le dépôt
      # d'avatar (un fichier) et les grants d'interface (`/interface_grants`).
      class PeopleController < BaseController
        before_action :set_membership, only: %i[role destroy remove_avatar]

        def index
          memberships = current_hub.memberships.includes(user: :interface_grants)
                                   .order("users.first_name", "users.last_name")
          render json: { people: memberships.map { |m| person_json(m) } }
        end

        # `invitees: [{ first_name, last_name, email_address }, …]` — ou, à
        # l'unité, `user: { … }` (la forme que l'écran tolère encore). `role`
        # (admin|member, défaut member) et `note` (le mot d'accompagnement de
        # l'e-mail) valent pour tout le lot.
        def create
          role = params[:role].presence
          if role && !Membership::ROLES.include?(role.to_s)
            return render_error("invalid_role", :unprocessable_content, allowed: Membership::ROLES)
          end

          resultat = HubInvitation.new(hub: current_hub, by: Current.user, role: role, note: params[:note])
                                  .inviter!(invitee_rows)
          return render_error("none_invited", :unprocessable_content) if resultat.touches.empty?

          render json: {
            invited: resultat.invites.map { |u| user_json(u) },
            added: resultat.ajoutes.map { |u| user_json(u) },
            # L'étape suivante de l'écran, « et maintenant, dans quels projets ? ».
            next: "POST /api/v1/hub_settings/invitation_assignments"
          }, status: :created
        end

        def role
          role = params.require(:role).to_s
          unless Membership::ROLES.include?(role)
            return render_error("invalid_role", :unprocessable_content, allowed: Membership::ROLES)
          end

          return render_error("last_admin", :unprocessable_content) unless @membership.changer_role!(role)

          render json: { person: person_json(@membership) }
        end

        def destroy
          return render_error("last_admin", :unprocessable_content) unless @membership.leave!

          head :no_content
        end

        def remove_avatar
          @membership.user.avatar.purge
          render json: { person: person_json(@membership.reload) }
        end

        private

        def set_membership
          @membership = current_hub.memberships.find(params[:id])
        end

        def invitee_rows
          champs = HubInvitation::CHAMPS
          lignes = params[:invitees]
          if lignes.is_a?(Array)
            return lignes.map { |l| l.respond_to?(:permit) ? l.permit(*champs) : {} }
          end

          [ params.fetch(:user, {}).permit(*champs) ]
        end

        def person_json(membership)
          user = membership.user
          user_json(user).merge(
            membership_id: membership.id,
            user_id: user.id,
            role: membership.role,
            avatar: user.avatar.attached?,
            interfaces: user.interface_grants.select { |g| g.hub_id == current_hub.id || g.source_hub_id == current_hub.id }
                            .map(&:interface).sort
          )
        end
      end
    end
  end
end
