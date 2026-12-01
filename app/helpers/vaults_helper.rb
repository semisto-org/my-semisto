module VaultsHelper
  # ISC-366 — la liste du coffre montre ce qu'elle contient : la photo elle-même
  # pour une image, la première page pour un PDF, au lieu d'une icône de type qui
  # ne dit rien. La vignette est une variante ActiveStorage : le chemin rendu ici
  # pointe le contrôleur de représentation, qui produit la variante à la première
  # demande puis la sert depuis le `VariantRecord` stocké — la liste ne recalcule
  # donc rien à chaque affichage, et son rendu ne bloque sur aucun traitement.
  THUMBNAIL_VARIANT = { resize_to_fill: [ 176, 176 ], saver: { quality: 80 } }.freeze

  # Chemin de la vignette d'un fichier, ou `nil` quand aucune vignette n'est
  # possible. `nil` n'est pas un défaut : c'est le repli vers l'icône de type,
  # attendu pour trois cas distincts —
  #   1. un type sans rendu (archive, tableur…) ;
  #   2. un PDF sur une machine sans `pdftoppm` (`previewable?` est alors faux) ;
  #   3. un blob dont le fichier manque du disque, cas courant sur une base de dev
  #      importée : sans ce garde-fou l'`<img>` partirait chercher une
  #      représentation que le service ne peut pas produire, et la vignette
  #      répondrait 404 au lieu de laisser la place à l'icône.
  def vault_thumbnail_path(attachment)
    representation = vault_thumbnail_representation(attachment)
    representation && cached_representation_path(representation)
  end

  private
    def vault_thumbnail_representation(attachment)
      return nil unless attachment.respond_to?(:attached?) && attachment.attached?
      return nil unless attachment.representable?
      return nil unless blob_stored?(attachment.blob)

      attachment.representation(THUMBNAIL_VARIANT)
    end

    # Le service est interrogé par élément affiché. C'est un `File.exist?` sur le
    # service disque utilisé par tous les environnements du projet ; si un jour un
    # service distant arrive, ce point est à remonter d'un cran (préchargement).
    def blob_stored?(blob)
      blob.present? && blob.service.exist?(blob.key)
    rescue StandardError
      false
    end
end
