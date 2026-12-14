class CardColumnsController < ApplicationController
  before_action :require_hub
  before_action :set_column, only: %i[update archive destroy collapse]

  # Dedicated column page — Not Now / Done open as their own page (Basecamp layout).
  def show
    @column = visible_recording!("CardColumn", params[:id])
    # La page d'une colonne vit dans l'app React (`RedirectionReact`), sauf pour une session
    # Academy ou un outil éteint : la page v1 reste alors servie.
    return if redirige_recording_vers_react(@column)

    @table = @column.parent
    @cards = @column.children.where(recordable_type: "Card").active.order(:position, :created_at)
    @cards = @cards.where("recordings.title ILIKE ?", "%#{params[:filter]}%") if params[:filter].present?
    @members = @column.bucket.assignable_users
    @comments = @column.comments.includes(:recordable)
  end

  # ISC-131 — la modale d'ajout de colonne (le board n'a plus de champ texte planté).
  def new
    @table = visible_recording!("CardTable", params[:card_table_id])
    # Hors modale (cadre Turbo `card_modal`) : « Ajouter une colonne » du tableau React.
    return if redirige_outil_vers_react(@table)

    @column = CardColumn.new(kind: "normal")
  end

  def create
    table = visible_recording!("CardTable", params[:card_table_id])
    # ISC-131 — la nouvelle colonne atterrit avant « Terminé » : la règle vit au
    # modèle (`CardColumn.add_to!`), que l'API appelle aussi.
    CardColumn.add_to!(table, creator: Current.user, title: column_params[:title])
    redirect_to card_table_path(table)
  end

  # Rename (ISC-131.1, guarded by renamable?) and/or recolor (ISC-131.2).
  def update
    # La matrice de réglages vit au modèle (`CardColumn#configure!`) : un réglage
    # interdit lève `CardColumn::Locked`, rendu ici en 403 comme avant.
    @column.recordable.configure!(column_params.slice(:title, :color, :on_hold_enabled))
    redirect_to card_table_path(@column.parent)
  rescue CardColumn::Locked
    head :forbidden
  end

  # ISC-131.3 — archive a work column, taking its cards along (system columns refused, ISC-121).
  # ISC-363 — l'archivage passe par `archive_with_children!` : le même `archived_at`
  # sur la colonne et ses cartes, ce qui rend la restauration en bloc exacte.
  def archive
    return head :forbidden unless @column.recordable.removable?
    @column.archive_with_children!
    redirect_to card_table_path(@column.parent), notice: t("flash.card_columns.archived")
  end

  # ISC-131.3 — move a work column to the trash (system columns refused, ISC-121).
  def destroy
    return head :forbidden unless @column.recordable.removable?
    return reject_non_empty unless empty?
    @column.trash!
    redirect_to card_table_path(@column.parent)
  end

  # ISC-362 — réordonner les colonnes DE TRAVAIL (décision Michael 2026-07-29 ;
  # écart assumé à l'article 1063, qui ne documente pas ce geste).
  #
  # La séquence est RECONSTRUITE plutôt que corrigée : Triage d'abord, puis les
  # colonnes de travail dans l'ordre demandé, puis Pas-maintenant, puis Terminé.
  # Une colonne système ne peut donc pas bouger, même si son id est postée — et
  # une id étrangère à ce tableau est ignorée (même garde que `tools#reorder`).
  def reorder
    table = visible_recording!("CardTable", params[:card_table_id])
    # La séquence reconstruite et la garde d'écriture vivent au modèle
    # (`CardColumn.reorder_in!`), que l'API appelle aussi.
    CardColumn.reorder_in!(table, reorder_params.map { |e| e[:id] }, actor: Current.user)
    head :no_content
  end

  # ISC-131.4 — collapse/expand this column for the current user only (work columns).
  def collapse
    return head :forbidden unless @column.recordable.collapsible?
    @column.toggle_collapse!(Current.user)
    redirect_to card_table_path(@column.parent)
  end

  private

  def set_column
    @column = visible_recording!("CardColumn", params[:id])
  end

  def column_params
    params.require(:card_column).permit(:title, :color, :on_hold_enabled)
  end

  def reorder_params
    params.permit(order: [ :id, :position ]).fetch(:order, []).map(&:to_h)
  end

  def empty? = !@column.recordable.holds_cards?

  def reject_non_empty
    redirect_to card_table_path(@column.parent), alert: t("flash.card_columns.not_empty")
  end
end
