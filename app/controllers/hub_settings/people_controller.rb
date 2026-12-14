module HubSettings
  class PeopleController < BaseController
    # ISC-205 — interfaces de la constellation gérables depuis « Personnes & rôles »
    # (décision 2026-07-02 c). Projecto n'est PAS ici : il s'obtient par simple
    # Membership (ISC-203).
    # 2026-10-27 (Michael) — In Situ, Nurserio, Planto (base végétale, gelée et
    # passée dans Semisto Designer) et le Terranova Builder (gelé) ne s'attribuent
    # plus d'ici. Les grants existants restent en base et ces écrans gardent leur
    # garde : on retire la pastille, pas la fonctionnalité.
    MANAGEABLE_INTERFACES = InterfaceGrant::GERABLES_DEPUIS_LE_HUB

    # La liste est en React (`/app/hub/reglages/personnes`) ; les gestes (POST, PATCH, DELETE) restent ici.
    # La vue v1 reste en place : plus aucune route GET ne la rend, ses gestes redirigent vers l'écran React.
    def index
      redirige_vers_react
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
      return redirect_to(hub_settings_people_path, alert: t("flash.people.last_admin_role")) unless membership.changer_role!(role_param)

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

      # Le geste vit dans `InterfaceGrant.accorder_depuis_hub` : l'écran v2 et
      # l'API l'appellent aussi.
      record = InterfaceGrant.accorder_depuis_hub(hub: current_hub, user: membership.user, interface: interface, par: Current.user)
      if record.persisted?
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
      record = InterfaceGrant.gouverne_par(current_hub, membership.user, interface)
      if record
        record.retirer_depuis_hub!(par: Current.user)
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

    # Décision 2026-09-01 (3) — un seul endroit nomme une interface :
    # `interface.<clé>`. Pas de `default:` : un libellé manquant doit se voir.
    def interface_label(interface)
      t("interface.#{interface}")
    end
  end
end
