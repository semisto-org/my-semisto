class FoldersController < ApplicationController
  before_action :require_hub
  before_action :set_folder, only: %i[show update destroy]

  def create
    current_hub.folders.create!(folder_params)
    redirect_to root_path, notice: t("flash.folders.created")
  end

  # Page dossier dédiée : liste les projets visibles du dossier (cartes riches).
  def show
    return if redirige_vers_react(id: @folder.id, hub: current_hub.id)

    @projects = @folder.projects.active.where(is_template: false)
                       .includes(:pole, :members, :tools).order(:name)
                       .select { |p| visible?(p) }
    # H5 (1159) — « l'activité du dossier seul » : la spine Event, scopée aux
    # projets du dossier VISIBLES par la personne. Un invite_only du dossier
    # dont on n'est pas membre n'y fuit rien — la liste ci-dessus porte déjà
    # la règle d'accès, le fil s'y adosse.
    @activity = Event.where(bucket_id: @projects.map(&:id)).recent
                     .includes(:actor, :bucket, :target).limit(12).to_a
    # Les archivés du dossier gardent une porte ICI aussi (même motif que
    # l'accueil : un lien discret, seulement quand il mène quelque part,
    # compté selon la même règle de visibilité que la page qu'il ouvre).
    @archived_count = Project.accessible_to(Current.user, current_hub)
                             .where(folder_id: @folder.id, status: "archived", is_template: false).count
  end

  def update
    @folder.update!(folder_params)
    redirect_to folder_path(@folder), notice: t("flash.folders.updated")
  end

  # `dependent: :nullify` : les projets du dossier sont déclassés, pas supprimés.
  def destroy
    @folder.destroy!
    redirect_to root_path, notice: t("flash.folders.deleted")
  end

  # PATCH /folders/reorder — #824. Le glisser-déposer de la rangée de dossiers
  # de l'accueil, sur le patron de `tools#reorder` : le client recalcule l'ordre
  # depuis le DOM et POSTe la rangée entière. La recherche est scopée à
  # `current_hub`, donc un id forgé pointant sur le dossier d'un autre hub est
  # simplement ignoré — l'isolation ne dépend pas du corps de la requête.
  def reorder
    Folder.reorder!(current_hub, reorder_params)
    head :no_content
  end

  private

  def set_folder
    @folder = current_hub.folders.find(params[:id])
  end

  # `icon` — #824 : l'emoji du dossier, édité avec son nom et sa couleur. Le
  # `.strip` vit au modèle (`normalizes :icon`).
  def folder_params
    params.require(:folder).permit(:name, :color, :icon)
  end

  def reorder_params
    @reorder_params ||= params.permit(order: [ :id, :position ]).fetch(:order, []).map(&:to_h)
  end

  def visible?(project)
    project.access == "all_access" || project.members.include?(Current.user) || current_membership&.admin?
  end
end
