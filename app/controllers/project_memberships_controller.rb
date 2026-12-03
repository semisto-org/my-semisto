class ProjectMembershipsController < ApplicationController
  before_action :require_hub

  # C0 / #122 B2: adding someone is a WRITE on the project, resolved like the
  # API door (`Api::V1::PeopleController#create`): a project the person cannot
  # write to (`Project.accessible_to`, which is what « Ses projets » narrows)
  # is not found, so nobody joins an invite_only project by posting themself in.
  # The new row's role comes from the model (`ProjectMembership`).
  def create
    project = Project.accessible_to(Current.user, current_hub).find(params[:project_id])
    user = current_hub.users.find(params[:user_id])
    project.project_memberships.find_or_create_by!(user: user)
    redirect_to project, notice: t("flash.project_memberships.added", name: user.display_name)
  end

  # Self-leave a project (#30) OR an admin removing someone. A plain member may
  # only remove themselves; removing anyone else requires hub admin. Recordings
  # the person authored stay put (no cascade from ProjectMembership).
  #
  # #814 — LA GARDE A CHANGÉ DE NATURE. Elle protégeait le CRÉATEUR : il ne
  # pouvait jamais quitter un projet, même après l'avoir passé à quelqu'un
  # d'autre, même s'il n'y travaillait plus depuis un an. Ce qu'on veut protéger
  # n'est pas une personne, c'est le fait qu'un projet ne se retrouve pas SANS
  # PERSONNE — un projet orphelin `invite_only` n'est plus joignable que par un
  # admin du hub, et personne ne sait qu'il existe. La garde est donc « il reste
  # quelqu'un d'autre », et elle vaut pour tout le monde, créateur compris.
  def destroy
    project = current_hub.projects.find(params[:project_id])
    target_id = params[:id].to_i
    self_leave = target_id == Current.user.id
    target = User.find_by(id: target_id)
    if target && project.last_human_member?(target)
      redirect_to project, alert: t("flash.project_memberships.last_member")
      return
    end
    # C0: it keeps a human « Admin du projet ».
    if target && project.last_human_admin?(target)
      redirect_to project, alert: t("flash.project_memberships.last_admin")
      return
    end
    # #1021 (ISC-862) — LE RETRAIT INDIVIDUEL DIT LA VÉRITÉ. Tant qu'un groupe
    # lié contient la personne, l'accès existe PAR LUI : le retirer d'ici ne
    # fermerait rien (la réconciliation le rouvrirait au premier changement).
    # On NOMME les groupes plutôt que de refuser sec — les deux gestes réels
    # sont sortir la personne du groupe, ou délier le groupe du projet. Le
    # modèle tient la même règle pour l'API et la console ; ici on la traduit.
    porteurs = target && project.groupes_porteurs(target).pluck(:name)
    if porteurs.present?
      redirect_to project, alert: t("flash.project_memberships.carried_by_groups",
                                    name: target.display_name, groups: porteurs.to_sentence)
      return
    end
    unless self_leave || current_membership&.admin?
      redirect_to project, alert: t("flash.project_memberships.not_allowed")
      return
    end
    project.project_memberships.where(user_id: target_id).destroy_all
    if self_leave
      redirect_to root_path, notice: t("flash.project_memberships.left")
    else
      redirect_to project, notice: t("flash.project_memberships.removed")
    end
  end
end
