class VaultItemsController < ApplicationController
  before_action :require_hub

  # ISC-154 — la barre de sélection ne débouchait que sur la corbeille. Elle porte
  # maintenant les gestes que Basecamp propose sur une sélection.
  BULK_ACTIONS = VaultBulk::ACTIONS

  # Actions groupées sur une multi-sélection du coffre.
  #
  # ISOLATION — le point qui compte : la sélection est TOUJOURS relue depuis
  # `vault.children`, lui-même trouvé via `visible_recordings` (donc scopé au hub
  # et aux projets accessibles). Un identifiant forgé dans la requête — élément
  # d'un autre coffre, d'un autre projet, d'un autre hub — ne rejoint jamais le
  # lot : il n'est simplement pas dans la relation. Aucune action ne prend un id
  # brut ; il n'y a pas de second chemin par où en glisser un.
  #
  # Chaque geste réutilise le mécanisme unitaire existant (`trash!`, `archive!`,
  # `duplicate_into!`, la réaffectation de parent) — pas de logique parallèle
  # pour le lot. Parité interface ↔ API : les gestes vivent dans `VaultBulk`.
  def bulk
    vault = visible_recording!("Vault", params[:vault_id])
    op = BULK_ACTIONS.include?(params[:bulk_action]) ? params[:bulk_action] : nil
    batch = VaultBulk.new(vault: vault, actor: Current.user, scope: visible_recordings)
    selection = batch.selection(params[:ids])

    return redirect_to(chemin_retour_coffre(vault), alert: t("flash.vault_items.bulk_empty")) if op.nil? || selection.empty?

    count = batch.call(op, selection, target_folder_id: params[:target_folder_id],
                                    title: params[:title], color: params[:color])

    redirect_to chemin_retour_coffre(vault), notice: t("flash.vault_items.bulk_#{op}", count: count)
  end
end
