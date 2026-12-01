module HubSettings
  class PeopleController < BaseController
    # ISC-205 — interfaces de la constellation gérables depuis « Personnes & rôles »
    # (décision 2026-07-02 c). Projecto n'est PAS ici : il s'obtient par simple
    # Membership (ISC-203).
    # 2026-10-27 (Michael) — In Situ, Nurserio, Planto (base végétale, gelée et
    # passée dans Semisto Designer) et le Terranova Builder (gelé) ne s'attribuent
    # plus d'ici. Les grants existants restent en base et ces écrans gardent leur
    # garde : on retire la pastille, pas la fonctionnalité.
    MANAGEABLE_INTERFACES = %w[financio administratio contacto conceptio academio].freeze

    def index
      @memberships = current_hub.memberships.includes(user: :interface_grants).order("users.first_name", "users.last_name")
      @manageable_interfaces = MANAGEABLE_INTERFACES
    end

    # #812 — on invite PLUSIEURS personnes d'un coup, avec un mot d'accompagnement,
    # et on enchaîne sur l'affectation aux projets. Le formulaire ne traitait qu'un
    # email : inviter les huit membres d'un pôle demandait huit allers-retours, et
    # chacun recevait un lien de réinitialisation nu, sans savoir de quoi il
    # s'agissait.
    def create
      # Le geste vit dans `HubInvitation` (#812) : l'API l'appelle aussi.
      resultat = HubInvitation.new(hub: current_hub, by: Current.user, role: params[:role], note: params[:note])
                              .inviter!(invitee_rows)
      invites, ajoutes = resultat.invites, resultat.ajoutes

      touches = invites + ajoutes
      return redirect_to(hub_settings_people_path, alert: t("flash.people.none_invited")) if touches.empty?

      # L'étape « et maintenant, dans quels projets ? ». Chez Basecamp elle suit
      # l'invitation immédiatement : quelqu'un ajouté au hub sans projet ouvre une
      # application vide et ne sait pas quoi en faire.
      redirect_to new_hub_settings_invitation_assignment_path(user_ids: touches.map(&:id)),
                  notice: t(invites.any? ? "flash.people.invited_count" : "flash.people.added", count: invites.size)
    end

    def role
      membership = current_hub.memberships.find(params[:id])
      membership.update!(role: role_param)
      redirect_to hub_settings_people_path, notice: t("flash.people.role_updated")
    end

    # Remove a person from this hub (#30, Basecamp art. 1093). Scoping the lookup
    # through current_hub.memberships gives hub isolation for free. The global
    # User and all their recordings survive — only their hub + project access is
    # cut. The last admin can't be removed (model guard backs this up).
    def destroy
      membership = current_hub.memberships.find(params[:id])
      if membership.leave!
        redirect_to hub_settings_people_path, notice: t("flash.people.removed")
      else
        redirect_to hub_settings_people_path, alert: t("flash.people.last_admin")
      end
    end

    # 1185 — "Send a login link": email the person a password-reset link so they
    # can (re)set their password and sign in. Reuses the existing reset mailer;
    # scoping through current_hub.memberships keeps it hub-isolated.
    def login_link
      membership = current_hub.memberships.find(params[:id])
      PasswordsMailer.reset(membership.user, from_admin: true).deliver_later
      redirect_to hub_settings_people_path, notice: t("flash.people.login_link_sent", name: membership.user.display_name)
    end

    # #76 — an admin sets another member's avatar. Lookup through the hub's
    # memberships gives hub isolation; the avatar itself lives on the global User.
    def update_avatar
      user = current_hub.memberships.find(params[:id]).user
      if user.update(avatar: params.require(:user).permit(:avatar)[:avatar])
        redirect_to hub_settings_people_path, notice: t("flash.people.avatar_updated", name: user.display_name)
      else
        redirect_to hub_settings_people_path, alert: user.errors.full_messages.to_sentence
      end
    end

    # #76 — an admin removes another member's avatar (back to initials).
    def remove_avatar
      user = current_hub.memberships.find(params[:id]).user
      user.avatar.purge
      redirect_to hub_settings_people_path, notice: t("flash.people.avatar_removed", name: user.display_name)
    end

    # ISC-205 / décision 2026-07-02 c — un admin attribue un grant d'interface à
    # une personne (auto-attribution comprise). Chaque grant trace `granted_by` et
    # le hub d'origine (hub pour les interfaces hub-scopées, source_hub pour Planto,
    # dont le hub reste null par contrainte). Une opération = un Event auditable.
    def grant
      membership = current_hub.memberships.find(params[:id])
      interface = params[:interface].to_s
      return redirect_to hub_settings_people_path, alert: t("flash.interface_grants.unknown") unless MANAGEABLE_INTERFACES.include?(interface)

      record = InterfaceGrant.new(user: membership.user, interface: interface, granted_by: Current.user)
      if InterfaceGrant::GLOBAL_INTERFACES.include?(interface)
        record.source_hub = current_hub # Planto : tracé réseau, hub null (contrainte DB)
      else
        record.hub = current_hub
      end

      if record.save
        record_grant_event("interface_grant_granted", record)
        redirect_to hub_settings_people_path,
          notice: t("flash.interface_grants.granted", interface: interface_label(interface), name: membership.user.display_name)
      else
        # Uniqueness (déjà accordé) ou régime hub : on remonte l'erreur.
        redirect_to hub_settings_people_path, alert: record.errors.full_messages.to_sentence
      end
    end

    # ISC-205 — révoque un grant d'interface géré depuis ce hub. Isolation : les
    # interfaces hub-scopées sont bornées à current_hub ; Planto n'est révocable
    # que par le hub qui l'a attribué (source_hub) — gouvernance réseau.
    def revoke_grant
      membership = current_hub.memberships.find(params[:id])
      interface = params[:interface].to_s
      record = manageable_grant(membership.user, interface)
      if record
        record_grant_event("interface_grant_revoked", record)
        record.destroy!
        redirect_to hub_settings_people_path,
          notice: t("flash.interface_grants.revoked", interface: interface_label(interface), name: membership.user.display_name)
      else
        redirect_to hub_settings_people_path, alert: t("flash.interface_grants.not_found")
      end
    end

    private

    # Les lignes du formulaire multi-invités. Tolère l'ancienne forme à un seul
    # `user[...]` : l'invitation depuis un projet et les tests d'API existants la
    # postent encore, et casser un appelant pour changer un écran serait payer
    # deux fois.
    def invitee_rows
      brutes = params[:invitees]
      lignes =
        case brutes
        when ActionController::Parameters then brutes.values
        when Array then brutes
        end
      champs = HubInvitation::CHAMPS # #1063 — `name` toléré, cf. `HubInvitation#assign_name`
      return Array(lignes).map { |l| l.respond_to?(:permit) ? l.permit(*champs) : l } if lignes.present?

      [ params.fetch(:user, {}).permit(*champs) ]
    end

    def role_param
      Membership::ROLES.include?(params[:role]) ? params[:role] : "member"
    end

    # Retrouve le grant révocable par ce hub pour une personne + interface donnée.
    def manageable_grant(user, interface)
      return nil unless MANAGEABLE_INTERFACES.include?(interface)
      scope = user.interface_grants.for_interface(interface)
      if InterfaceGrant::GLOBAL_INTERFACES.include?(interface)
        scope.where(hub_id: nil, source_hub_id: current_hub.id).first
      else
        scope.where(hub_id: current_hub.id).first
      end
    end

    # Décision 2026-09-01 (3) — un seul endroit nomme une interface :
    # `interface.<clé>`. Pas de `default:` : un libellé manquant doit se voir.
    def interface_label(interface)
      t("interface.#{interface}")
    end

    def record_grant_event(action, record)
      Event.create!(
        action: action,
        actor: Current.user,
        target: record,
        details: { interface: record.interface, user_id: record.user_id, hub_id: record.hub_id, source_hub_id: record.source_hub_id }
      )
    end
  end
end
