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

    def show
      @members = @project.members.par_nom
      @memberships_by_user = current_hub.memberships.where(user_id: @members.map(&:id)).index_by(&:user_id)
      @project_memberships_by_user = @project.project_memberships.index_by(&:user_id)
      @current_pm = @project_memberships_by_user[Current.user.id]
      @candidates = current_hub.users.where.not(id: @project.member_ids).par_nom
      @groups = current_hub.groups.order(:name).preload(:users)
      @can_manage = current_membership&.admin?

      # #1283 — QUAND LE GESTE N'EST PAS LÀ, L'ÉCRAN DIT POURQUOI. La page se
      # rendait SANS UN MOT pour qui n'est pas admin du hub : ni boîte
      # d'invitation, ni bouton « retirer », ni motif — juste une liste de noms.
      # Le retour #1283 montre exactement l'erreur que ce silence fabrique : la
      # personne a cherché la cause du côté de la PROPRIÉTÉ du projet (« je ne
      # suis pas -encore- propriétaire »), alors que la couronne 👑 ne donne
      # aucun droit ici — c'est le rôle HUB qui décide, et il ne se lit nulle
      # part sur cet écran. On nomme donc la règle ET les personnes à qui
      # demander, puisque c'est le seul geste qui reste à sa portée.
      #
      # Nova est écartée : elle est membre de tout projet et ne répond pas à une
      # demande d'invitation.
      @hub_admins = @can_manage ? [] : hub_admins

      # #1021 (ISC-860/862) — de quoi rendre la grille ACTIONNABLE et le retrait
      # HONNÊTE. Trois lectures, aucune règle : la règle vit dans `ProjectGroup`
      # et `GroupMembership` (l'écran n'en est qu'une porte parmi l'API et
      # l'import).
      @groupes_lies = @project.project_groups.pluck(:group_id).to_set
      derivees = @project.project_memberships.derivees.pluck(:user_id).to_set
      # « combien de ses membres sont ici PAR ce groupe » : les dérivées, pas les
      # invitées en propre — même quand le groupe les apporte aussi.
      @derives_par_groupe = @groups.to_h { |g| [ g.id, g.users.count { |u| derivees.include?(u.id) } ] }
      # …et l'inverse : qui, dans la liste des membres, tient son accès d'un
      # groupe lié. C'est ce que le bouton « retirer » doit NOMMER.
      @porteurs_par_user = Hash.new { |h, k| h[k] = [] }
      @groups.each do |g|
        next unless @groupes_lies.include?(g.id)
        g.users.each { |u| @porteurs_par_user[u.id] << g }
      end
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

    # #1283 — les personnes qui PEUVENT, dans ce hub. Même définition que la
    # garde `require_manage!` (la Membership hub de rôle « admin ») : une
    # seconde façon de dire qui décide finirait par diverger de celle qui refuse.
    def hub_admins
      current_hub.users
                 .where.not(kind: "ai")
                 .where(id: current_hub.memberships.where(role: "admin").select(:user_id))
                 .par_nom
    end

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
