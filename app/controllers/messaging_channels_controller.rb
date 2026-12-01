# Créer un canal depuis la Messagerie (Michael, 2026-10-28).
#
# « Un utilisateur doit pouvoir créer un canal. Ça ouvre une modale qui demande
# de sélectionner le projet concerné (dont il faut faire partie explicitement,
# pas juste parce qu'on y aurait un accès ouvert), puis le nom du canal, puis ça
# affiche le nouveau canal une fois créé. »
#
# Un canal EST un salon Chat de projet : la création passe par le même geste que
# le bouton « Chat » de la barre du projet (`Projects::ChatsController#salons`),
# `Project#install_tool!` — on n'écrit pas une seconde façon de faire un salon.
#
# Les projets proposés sont ceux dont la personne est MEMBRE (une
# `ProjectMembership`, en propre ou par un groupe) : un projet `all_access` où
# l'on n'est pas membre n'y figure pas, et un admin du hub n'y voit pas non plus
# ceux dont il n'est pas membre. C'est la même règle que celle qui range les
# canaux dans la colonne (`Campfire.ids_for_member`) : le canal créé y apparaît
# donc forcément.
class MessagingChannelsController < ApplicationController
  before_action :require_hub
  before_action -> { head :forbidden unless Tool.hub_offers?("campfire", current_hub) }

  def new
    @projects = eligible_projects
    @project_id = params[:project_id].presence
    load_messagerie
  end

  def create
    @projects = eligible_projects
    @project_id = params[:project_id].presence
    @name = params[:name].to_s.strip
    project = @projects.find { |p| p.id.to_s == @project_id.to_s }

    @error = if project.nil? then t("messaging_channels.project_required")
    elsif @name.blank? then t("messaging_channels.name_required")
    end
    if @error
      load_messagerie
      return render(:new, status: :unprocessable_entity)
    end

    # Un canal ajouté à un chat désactivé le rallume, comme depuis le projet.
    # Mais un projet qui n'a encore AUCUN salon ne reçoit pas « Général » en
    # plus : le canal qu'on vient de nommer est son premier.
    project.enable_chat!(creator: Current.user) if project.salons.any? && !project.chat_enabled?
    tool = project.install_tool!(kind: "campfire", name: @name.first(80), creator: Current.user)
    redirect_to messagerie_salon_path(tool.root_recording), status: :see_other
  end

  # La page entière (hors frame) se rend dans le cadre de la Messagerie : elle
  # garde donc la règle du panneau sans chrome des écrans de `messagerie`.
  def dans_panneau_messagerie?
    params[:panneau] == "1" || request.headers["X-Panneau-Messagerie"] == "1"
  end

  private

  # La colonne des canaux, seulement quand la page entière la montre.
  def load_messagerie
    @messagerie = Messagerie.new(user: Current.user, hub: current_hub) unless turbo_frame_request?
  end

  def eligible_projects
    current_hub.projects.active.where(is_template: false)
               .where(id: ProjectMembership.where(user_id: Current.user.id).select(:project_id))
               .includes(:pole).to_a
  end
end
