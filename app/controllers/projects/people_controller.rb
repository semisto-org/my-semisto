module Projects
  # #52 — écran « Personnes » du projet (fil d'Ariane = projet).
  #
  # Réunit la liste des membres du projet (avatar, rôle HUB, couronne sur le·la
  # creator), l'invitation (relier un User du hub — existant ou créé/invité — au
  # projet), la promotion/rétrogradation (au niveau HUB, comme Adminland), et la
  # grille des groupes du hub (ISC-46, créés via Projects::GroupsController).
  #
  # Les rôles sont hub-level : « admin » et « membre » qualifient la Membership
  # du hub, pas la ProjectMembership (qui n'a pas de rôle propre). Inviter ou
  # gérer les rôles exige donc d'être admin du hub courant.
  class PeopleController < ApplicationController
    before_action :require_hub
    before_action :set_project
    before_action :require_manage!, only: [ :create, :role ]

    # v2 : l'écran « Personnes » est refait en React (`/app/projets/:id/personnes`,
    # API `GET /api/v1/my/projects/:id/people`). La liste, les rôles, l'ajout, le
    # retrait, les notifications, la bascule d'accès, les groupes (créer, lier,
    # délier), la sourdine et le message à une personne y vivent. La garde de
    # visibilité (`set_project`) passe AVANT : un projet fermé ou d'un autre hub
    # reste un 404, jamais une redirection qui confirmerait son existence.
    def show
      redirect_to "/app/projets/#{@project.id}/personnes"
    end

    # Inviter dans l'aventure — un LOT de personnes en un geste (#780). Chaque
    # invitée est soit une personne du hub choisie dans le sélecteur (`user_ids`),
    # soit une adresse e-mail inconnue à créer (`emails`). Idempotent.
    #
    # Trois invariants que le passage au lot ne doit pas emporter :
    #   1. le rôle ne s'applique QU'À LA CRÉATION de la Membership hub — ajouter
    #      quelqu'un à un projet ne le rétrograde ni ne le promeut au hub ;
    #   2. relier deux fois la même personne ne duplique rien et ne lève pas ;
    #   3. l'e-mail respecte la période calme (ISC-614), par personne.
    def create
      ids, emails = invitee_params
      if ids.empty? && emails.empty?
        redirect_to(project_people_path(@project), alert: t("flash.project_people.email_required")) and return
      end

      # #780 — la mécanique du lot (rôle à la création seulement, idempotence,
      # période calme) vit dans `ProjectInvitation`, que l'API appelle aussi.
      resultat = ProjectInvitation.new(project: @project, hub: current_hub, inviter: Current.user,
                                       role: role_param).call(user_ids: ids, emails: emails)
      added = resultat.added
      failed = resultat.failed
      redirect_to project_people_path(@project), **invite_feedback(added, failed)
    end

    # Promotion / rétrogradation : agit sur la Membership HUB (réutilise la
    # sémantique de HubSettings::PeopleController#role). La garde dernier-admin du
    # modèle Membership (validation `pas_le_dernier_admin`) refuse la
    # rétrogradation du dernier admin : son message part en alerte.
    def role
      membership = current_hub.memberships.find(params[:id])
      if membership.update(role: role_param)
        redirect_to project_people_path(@project), notice: t("flash.project_people.role_updated")
      else
        redirect_to project_people_path(@project), alert: membership.errors.full_messages.to_sentence
      end
    end

    # Chaque personne coupe/active SES notifications pour ce projet (parité
    # Basecamp « Get notifications about this project »). Agit uniquement sur sa
    # propre ProjectMembership — jamais sur celle d'autrui — donc pas de garde
    # admin ici : n'importe quel membre gère ses propres notifications.
    def notifications
      pm = @project.project_memberships.find_by(user: Current.user)
      pm&.update(notify: !pm.notify)
      redirect_to project_people_path(@project), notice: t("flash.project_people.notifications_updated")
    end

    private

    def invitee_params
      ids = Array(params[:user_ids]).map(&:to_s).reject(&:blank?).uniq
      emails = (Array(params[:emails]) + [ params[:email_address] ])
               .map { |e| e.to_s.strip.downcase }.reject(&:blank?).uniq
      [ ids, emails ]
    end

    # Le lot rend compte de LUI-MÊME : combien sont entrées, et lesquelles ont
    # échoué. Un lot où tout échoue est une alerte, pas une bonne nouvelle.
    def invite_feedback(added, failed)
      notice = t("flash.project_people.invited", count: added.size) if added.any?
      rejected = t("flash.project_people.invite_failed", emails: failed.to_sentence) if failed.any?
      return { alert: rejected } if added.empty? && failed.any?
      return { notice: [ notice, rejected ].compact.join(" ") } if failed.any?

      { notice: notice || t("flash.project_people.already_members") }
    end

    def set_project
      @project = current_hub.projects.find(params[:project_id])
      head :not_found unless visible?(@project)
    end

    # Même règle de visibilité que ProjectsController#show.
    def visible?(project)
      project.access == "all_access" || project.members.include?(Current.user) || current_membership&.admin?
    end

    def require_manage!
      redirect_to project_people_path(@project), alert: t("flash.project_people.not_allowed") unless current_membership&.admin?
    end

    def role_param
      Membership::ROLES.include?(params[:role]) ? params[:role] : "member"
    end
  end
end
