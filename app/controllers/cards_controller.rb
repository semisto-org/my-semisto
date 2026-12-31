class CardsController < ApplicationController
  before_action :require_hub

  # 3e relecture #292 : un assigné qui ne voit pas le projet est refusé avant
  # toute écriture (carte ou sous-tâche ; l'écran n'offre que `assignable_users`).
  rescue_from TodoComposer::NotProjectMembers do
    redirect_back fallback_location: root_path, alert: t("flash.cards.assignees_not_members")
  end

  def new
    @column = visible_recording!("CardColumn", params[:card_column_id])
    # Hors modale (cadre Turbo `card_modal`) : le composeur React d'une carte, réglé sur cette colonne. Le tableau
    # est celui de la colonne (jamais celui de la requête).
    return if redirects_tool_to_react(@column, tableau: @column.parent_id)

    @card = Card.new
    @members = @column.bucket.assignable_users
  end

  def show
    @card = visible_recording!("Card", params[:id])
    # La page d'une carte vit dans l'app React (`ReactRedirect`), sauf pour une session Academy
    # ou un outil éteint : la page v1 reste alors servie.
    return if redirects_recording_to_react(@card)

    @table = @card.parent.parent
    @columns = @table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at)
    @members = @card.bucket.assignable_users
    @comments = @card.comments.includes(:recordable)
    # ISC-134.1 — fil daté (commentaires + déplacements) et cibles Déplacer/Copier,
    # tous deux hérités de la spine : mêmes helpers que la fiche message.
    @thread = @card.thread
    @move_targets = current_hub.projects.active.where.not(id: @card.bucket_id).order(:name)
  end

  def edit
    @card = visible_recording!("Card", params[:id])
    # « Modifier » vit dans l'app React (titre, échéance, assignés, notes et fichiers
    # joints, en place sur la page de la carte). La v1 garde les projets Academy et
    # les notes à pièce non-fichier (filet, fichier supprimé, image distante) : l'éditeur
    # de l'app ne saurait pas la garder.
    unless @card.bucket&.kind == "academy" || !RecordingThread.editable_source_with_attachments?(@card.recordable.content)
      return redirect_to("/app/projects/#{@card.bucket_id}/cards/#{@card.id}")
    end

    @members = @card.bucket.assignable_users
  end

  def create
    column = visible_recording!("CardColumn", params[:card_column_id])
    # Parité interface ↔ API — la pose vit au modèle (`Card.post!`) : contenu,
    # assignés, sous-tâches, trace, et ISC-130 — les guetteurs de la colonne
    # sont prévenus de chaque nouvelle carte (pas l'auteur).
    Card.post!(column, creator: Current.user, title: card_params[:title], due_on: card_params[:due_on],
                       content: card_params[:content], assignee_ids: card_params[:assignee_ids],
                       subtasks: subtask_rows)
    if params[:add_another].present?
      # ISC-123/124 — « Enregistrer et nouvelle » revient au tableau en demandant
      # la RÉOUVERTURE de la modale sur la même colonne (`add_to`), plutôt que de
      # servir le formulaire en page pleine : le geste reste dans la modale.
      redirect_to card_table_path(column.parent, add_to: column.id)
    else
      redirect_to card_table_path(column.parent), notice: t("flash.cards.added")
    end
  end

  # Move a card to another column (board / "Move along to…" / drag-and-drop) OR edit its fields.
  def update
    card = visible_recording!("Card", params[:id])
    if (raw = card_params[:card_column_id]).present?
      # "[Col]: On hold" destinations encode the column id as "<id>:hold" (ISC-129).
      on_hold = raw.to_s.end_with?(":hold")
      target = visible_recording!("CardColumn", raw.to_s.split(":").first)
      # Le geste vit sur le modèle (ISC-440) : horodatage « Terminé », mise en
      # attente et trace au fil s'y trouvent une seule fois, pour que le web et
      # l'API déplacent une carte exactement de la même façon.
      card.recordable.move_to!(target, actor: Current.user, on_hold: on_hold, position: card_params[:position])
      redirect_to card_table_path(target.parent)
    else
      # #252 — mises à jour PAR CLÉ POSTÉE : la fiche édite désormais l'échéance ou
      # les assignés seuls (divulgations inline) ; un patch partiel ne doit jamais
      # écraser les clés absentes. La règle vit au modèle (`Card#revise!`).
      card.recordable.revised!(card_params.slice(:title, :due_on, :content, :assignee_ids))
      redirect_to card_path(card)
    end
  end

  private

  # ISC-124/126 — subtasks typed on the creation form become child Todo
  # recordings (same shape/behavior as the card detail's "add subtask";
  # no parallel architecture). Rows keyed by index → posted in author order.
  def subtask_rows
    rows = params[:subtasks]
    return [] if rows.blank?

    rows = rows.respond_to?(:values) ? rows.values : Array(rows)
    rows.map { |attrs| attrs.respond_to?(:permit) ? attrs.permit(:title, :due_on, assignee_ids: []).to_h : attrs }
  end

  # Place `card` at `index` among its column siblings and renumber positions (ISC-128 drag reorder).
  def card_params
    params.require(:card).permit(:title, :due_on, :content, :card_column_id, :position, assignee_ids: [])
  end
end
