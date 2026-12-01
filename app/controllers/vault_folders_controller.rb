class VaultFoldersController < ApplicationController
  before_action :require_hub

  def create
    parent = visible_recording!("Vault", params[:vault_id])
    Recording.compose!(
      bucket: parent.bucket, creator: Current.user, parent: parent,
      recordable: Vault.new, title: params.require(:folder).permit(:title)[:title]
    )
    redirect_to chemin_retour_coffre(parent), notice: t("flash.vault_folders.created")
  end

  # #569 — ouvrir / replier un dossier EN PLACE, pour ce lecteur seulement —
  # l'état au serveur (calque de column_collapses) : ouvert ici, ouvert depuis
  # n'importe quel appareil. Le `<details>` reste instantané côté client ; ce
  # PATCH n'est que l'enregistrement d'état (fetch silencieux, pas de navigation).
  #
  # Le point délicat est le repli quand « garder les dossiers ouverts » est
  # actif. Basecamp éteint alors l'interrupteur — le réglage suit l'intention,
  # il ne la contredit pas. Mais l'éteindre nu replierait TOUS les dossiers d'un
  # coup, alors que le lecteur n'en a replié qu'un. On fige donc l'état des
  # autres avant : ils restent ouverts, seul celui qu'on vient de fermer se ferme.
  def toggle
    folder = visible_recording!("Vault", params[:id])
    if ActiveModel::Type::Boolean.new.cast(params[:open])
      folder.expand!(Current.user)
    else
      if Current.user.keep_folders_open?
        materialize_siblings(folder)
        Current.user.update!(keep_folders_open: false)
      end
      folder.collapse!(Current.user)
    end
    head :no_content
  end

  # L'interrupteur nommé. Préférence personnelle : l'activer n'ouvre rien chez
  # les autres — et n'écrit AUCUNE ligne d'expansion (il ouvre tout, tant qu'il
  # est actif ; les lignes ne naissent qu'à la matérialisation du repli manuel).
  def keep_open
    Current.user.update!(keep_folders_open: ActiveModel::Type::Boolean.new.cast(params[:keep_open]) || false)
    head :no_content
  end

  private

  # Fige l'état visible des AUTRES dossiers du même coffre avant d'éteindre
  # l'interrupteur, pour qu'ils ne se referment pas avec lui.
  def materialize_siblings(folder)
    (folder.parent || folder).children.active
                             .where(recordable_type: "Vault").where.not(id: folder.id)
                             .each { |sibling| sibling.expand!(Current.user) }
  end
end
