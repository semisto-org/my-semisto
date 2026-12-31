class VaultsController < ApplicationController
  before_action :require_hub

  include VaultScreen

  # #970 — l'ordre vit dans `VaultOrdering`, que la page d'un fichier lit aussi
  # pour ses flèches précédent/suivant. Un seul tri, donc une seule vérité.
  SORTS = VaultOrdering::SORTS

  # Docs & Files (art. 1069). Le chargement vit dans `VaultScreen`, que la
  # lentille Academy partage (`Academio::DocumentsController`).
  def show
    vault = visible_recording!("Vault", params[:id])
    # PR « racines d'outil » : la racine d'un coffre et ses dossiers sont l'écran React ; la v1 reste servie en `?ancienne=1`
    # (sondes, bancs), pour un dossier que l'écran React ne lit pas (corbeille, hors coffre visible), une session Academy,
    # un gabarit, un outil éteint, la prise d'identité et un cadre Turbo (le filtre vivant, l'aperçu d'un dossier).
    sort = VaultOrdering.normalize(params[:sort])
    type = params[:type] if VaultScreen::TYPES.include?(params[:type])
    extension = params[:file_type].to_s.downcase[/\A[a-z0-9]{1,12}\z/]
    return if redirige_coffre_vers_react(vault, sort: (sort unless sort == VaultOrdering::DEFAULT), type: type, file_type: extension)

    charger_ecran_du_coffre(vault)
  end

  # V4 — le contenu d'un dossier SANS quitter la liste.
  #
  # Chez eux, un dossier s'ouvre EN PLACE : trois dossiers à inspecter, c'est
  # trois triangles. Chez nous c'était trois allers-retours, et on perdait son
  # filtre, son tri et sa place à chaque fois.
  #
  # Frame paresseuse : le coffre garde son coût d'affichage quand personne
  # n'ouvre rien, et on ne charge que ce qu'on regarde.
  def apercu
    @folder = visible_recording!("Vault", params[:id])
    @items = @folder.children.active
                    .order(Arel.sql("CASE recordable_type WHEN 'Vault' THEN 0 ELSE 1 END"), :title)
                    .preload(:recordable)
    render layout: false
  end

  # V2 — « Sort manually ». L'ordre rangé à la main est une donnée du coffre, pas
  # une préférence de lecture : rangé par l'un, il vaut pour tous. D'où le
  # serveur, là où « garder les dossiers ouverts » reste dans le navigateur.
  def reorder
    vault = visible_recording!("Vault", params[:id])
    # #1170 (ISC-1072) — `update_all` NE DÉCLENCHE AUCUN CALLBACK : la garde
    # d'écriture et le bornage au coffre vivent dans `Vault.reorder_children!`,
    # que l'API appelle aussi.
    Vault.reorder_children!(vault, params[:ids], actor: Current.user)
    head :no_content
  end

  # ISC-158 — « Télécharger ce dossier » : enfile la construction du zip (async) et
  # répond tout de suite. Le lien de téléchargement apparaît dans le coffre une fois
  # l'archive prête. Isolation hub : un coffre d'un autre hub est introuvable → 404.
  def download
    vault = visible_recording!("Vault", params[:id])
    # L'écriture se vérifie AVANT de toucher à l'archive : un lecteur recevrait le 403 de `update!`
    # APRÈS avoir détruit l'archive partagée de tous.
    return refuser_lecture_seule unless vault.bucket&.writable_by?(Current.user)

    # ISC-158 — l'archive précédente part AVANT la reconstruction : la garder
    # afficherait un lien « prête » qui pointe la version d'hier pendant tout le
    # temps de la nouvelle. On horodate la demande, ce qui donne à la page de
    # quoi dire « en préparation » — et de quoi cesser de le dire.
    vault.recordable.archive.purge if vault.recordable.archive.attached?
    vault.recordable.update!(archive_requested_at: Time.current)
    VaultZipJob.perform_later(vault_recording_id: vault.id, user_id: Current.user.id)
    redirect_to chemin_retour_coffre(vault), notice: t("flash.vaults.archive_preparing")
  end
end
