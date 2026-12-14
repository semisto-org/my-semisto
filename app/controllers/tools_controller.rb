class ToolsController < ApplicationController
  before_action :require_hub

  # #1025 — le sélecteur n'offre plus que ce que le hub propose ; le POST le
  # VÉRIFIE. Sans cette garde, un formulaire forgé (ou une page laissée ouverte
  # avant la bascule) réinstallerait exactement l'outil que l'admin vient
  # d'éteindre — la porte d'entrée resterait ouverte pendant qu'on la ferme.
  def create
    project = current_hub.projects.find(params[:project_id])
    return head :forbidden unless project.manageable_by?(Current.user)

    kind = params[:kind].to_s
    # Le Chat a son propre geste (`Projects::ChatsController#salons`).
    unless project.dock_installable_kinds(current_hub).include?(kind)
      return redirect_to(tabs_settings_path(project), alert: t("ui.tools_forbidden_kind"))
    end

    project.install_tool!(kind: kind, name: params[:name].presence, url: params[:url].presence, creator: Current.user)
    redirect_to tabs_settings_path(project), notice: t("flash.tools.added")
  rescue ActiveRecord::RecordInvalid => e
    # Une URL qui n'est pas celle d'une carte du Designer : le refus se DIT.
    redirect_to tabs_settings_path(project), alert: t("flash.tools.update_failed", errors: e.record.errors.full_messages.to_sentence)
  end

  # La bascule Basecamp (« Customize tools ») — décision Michael 2026-08-04.
  # ÉTEINDRE, pas supprimer : `enabled` bascule, les données restent, l'écran
  # reste joignable par lien direct (doctrine HIDDEN_KINDS). Même règle d'accès
  # que le réagencement : membre du projet ou admin du hub. C0 : régler un outil
  # (l'ajouter, le renommer, l'éteindre, le retirer) est un réglage du projet,
  # réservé à ses admins (`Project#manageable_by?`) ; le réagencement reste à
  # tout membre.
  def update
    project = current_hub.projects.find(params[:project_id])
    return head :forbidden unless project.manageable_by?(Current.user)

    tool = project.tools.find(params[:id])
    # #808 / #825 — la règle (nom vidé = défaut du hub, URL du seul lien
    # externe, réglages bornés PAR TYPE) vit au modèle : `Tool#update_instance`,
    # que l'API appelle aussi.
    raw = params.require(:tool)
    if tool.update_instance(raw.permit(:enabled, :name, :url, :description), settings: raw[:settings])
      redirect_to tabs_settings_path(project), notice: t("flash.tools.updated")
    else
      # Une URL vidée sur un lien externe est refusée par le modèle : le refus se
      # DIT, il ne rend pas un 500 que Turbo avalerait.
      redirect_to edit_project_tool_path(project, tool),
                  alert: t("flash.tools.update_failed", errors: tool.errors.full_messages.to_sentence)
    end
  end

  # #808 — l'écran de réglages d'une INSTANCE d'outil (renommer, et pour un lien
  # externe son URL et sa description). Un ÉCRAN et non une ligne du ··· : le
  # panneau se referme au clic extérieur, ce qui condamne la saisie d'une URL.
  # Même raisonnement que « Réglages du projet ».
  def edit
    @project = current_hub.projects.find(params[:project_id])
    return head :forbidden unless @project.manageable_by?(Current.user)

    @tool = @project.tools.find(params[:id])
    # v2 (2026-12) : « Réglages de l'outil » est un écran React, pour les outils des onglets ET pour le Chat et le
    # Calendrier (`ReglagesDuProjet#outils_hors_onglets`). La page v1 reste servie sur `?ancienne=1` (les bancs qui la
    # lisent), en prise d'identité (l'écran React ne s'ouvre pas au nom de quelqu'un d'autre), dans un cadre Turbo,
    # pour un gabarit ou le projet du Builder (sans écran React) et pour un outil que l'écran ne montre pas (masqué
    # par le hub). La garde (`manageable_by?`, `find` dans le hub) a déjà tranché : un refus reste un refus.
    return if turbo_frame_request? || @project.is_template? || @project.builder?
    return unless ReglagesDuProjet.regle_en_react?(@project, @tool, current_hub)

    redirige_ecran_du_hub_vers_react(id: @tool.id, projet: @project.id)
  end

  # 1076 — suppression d'un lien externe (DELETE dédié).
  # #808 — et, depuis, de toute instance VIDE. Un « Tableau de cartes » ajouté
  # par erreur restait installé pour toujours : le retrait était borné au seul
  # `external_link`. La borne devient le CONTENU, pas le type — on ne retire que
  # ce dont personne ne se sert (`Tool#empty?`), et le refus se dit en français
  # plutôt que de rendre un 403 muet. Un lien externe n'a pas de contenu à
  # perdre : il reste retirable à tout moment.
  def destroy
    project = current_hub.projects.find(params[:project_id])
    return head :forbidden unless project.manageable_by?(Current.user)

    tool = project.tools.find(params[:id])
    unless tool.removable?
      return redirect_to(edit_project_tool_path(project, tool),
                         alert: t("flash.tools.remove_not_empty", tool: tool.display_name))
    end

    tool.destroy!
    redirect_to tabs_settings_path(project), notice: t("flash.tools.removed")
  end

  # PATCH /projects/:project_id/tools/reorder
  # Persists the (column, position) layout of a project's tools after a
  # drag-and-drop on the project home. Hub isolation comes from scoping the
  # lookup through current_hub; project membership is required so a non-member
  # of the project cannot rearrange someone else's home.
  def reorder
    project = current_hub.projects.find(params[:project_id])
    return head :forbidden unless project_member?(project)

    project.apply_tools_layout!(reorder_params)
    head :no_content
  end

  private

  # 2026-10-28 — ajouter, régler ou retirer un outil se fait depuis les onglets
  # de « Réglages du projet » : on y revient.
  def tabs_settings_path(project) = edit_project_path(project, anchor: "project-tabs-settings")

  def project_member?(project)
    project.members.include?(Current.user) || current_membership&.admin?
  end

  def reorder_params
    params.permit(order: [ :id, :column, :position ]).fetch(:order, []).map(&:to_h)
  end
end
