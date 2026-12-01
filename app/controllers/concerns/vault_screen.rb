# L'ÉCRAN D'UN COFFRE (Docs & Files), chargé en un seul endroit.
#
# 2026-10-08 (Michael) — la lentille Academy rend le coffre du projet Academy
# dans sa propre page : mêmes enregistrements, même écran, aucun modèle de plus.
# Le chargement vivait dans `VaultsController#show` ; il est sorti ici pour que
# les deux pages lisent exactement les mêmes filtres, tris et dossiers ouverts —
# deux copies auraient divergé au premier filtre ajouté.
module VaultScreen
  extend ActiveSupport::Concern

  TYPES = %w[folders documents uploads cloud_links].freeze

  private

  # Docs & Files (art. 1069) : contenu du coffre, trié et filtrable par type.
  def charger_ecran_du_coffre(vault)
    @vault = vault
    @sort  = VaultOrdering.normalize(params[:sort])
    @type  = TYPES.include?(params[:type]) ? params[:type] : nil

    # « Filter… » de Basecamp, relevé sur leur écran Docs & Files (barre :
    # New… · All files · Docs · File type · Sort manually · Filter…). Nous avions
    # le filtre par type et le tri, pas le champ libre — et un coffre de chantier
    # se remplit vite : retrouver « le devis de la clôture » à l'œil ne tient plus
    # passé vingt pièces.
    @q = params[:q].to_s.strip.presence
    children = @vault.children.active
    children = children.where(id: Recording.search(@q).select(:id)) if @q

    # Filtre par TYPE DE FICHIER — leur « File type », relevé le 2026-08-01 :
    # `?file_type=documents`, `?file_type=avif`. Ce ne sont pas des entrées en
    # dur : la liste est celle des extensions RÉELLEMENT présentes dans ce coffre.
    # Une entrée « Images » figée mentirait sur un coffre de PDF ; celle-ci ne
    # propose que ce qu'on peut effectivement y trouver.
    @file_types = file_types_present(children)
    @file_type = @file_types.include?(params[:file_type]) ? params[:file_type] : nil
    children = children.where(id: recordings_of_file_type(children, @file_type)) if @file_type
    @subfolders = show_type?("folders")   ? sort_scope(children.where(recordable_type: "Vault")) : Recording.none
    @documents  = show_type?("documents") ? sort_scope(children.where(recordable_type: "Document")) : Recording.none
    @uploads    = show_type?("uploads")   ? sort_scope(children.where(recordable_type: "Upload")) : Recording.none
    @cloud_links = show_type?("cloud_links") ? sort_scope(children.where(recordable_type: "CloudLink")) : Recording.none
    @total = @subfolders.size + @documents.size + @uploads.size + @cloud_links.size

    # #569 — quels dossiers CE lecteur voit ouverts. L'interrupteur ouvre tout
    # sans écrire de lignes ; sinon chaque dossier porte la sienne
    # (folder_expansions, calque de column_collapses : la présence porte le sens).
    @open_folder_ids = if Current.user.keep_folders_open?
      @subfolders.map(&:id)
    else
      FolderExpansion.where(user: Current.user, recording_id: @subfolders.map(&:id)).pluck(:recording_id)
    end

    # Tri manuel : une seule liste, tous types mêlés, dans l'ordre rangé à la
    # main. `position` sur la spine — la colonne existait, personne ne s'en
    # servait pour le coffre.
    @ordered = (@subfolders.to_a + @documents.to_a + @uploads.to_a + @cloud_links.to_a)
                 .sort_by { |r| [ r.position || Float::INFINITY, r.title.to_s ] } if @sort == "manual"
  end

  def show_type?(type) = @type.nil? || @type == type

  # Les extensions présentes dans ce coffre, par ordre alphabétique. On lit le
  # nom du fichier attaché : le type MIME dirait « application/vnd.openxml… »,
  # que personne ne reconnaît, là où « xlsx » se lit d'un coup d'œil.
  def file_types_present(children)
    uploads = Upload.where(id: children.where(recordable_type: "Upload").select(:recordable_id))
    ActiveStorage::Attachment.where(record_type: "Upload", record_id: uploads.select(:id), name: "file")
                             .includes(:blob)
                             .filter_map { |a| File.extname(a.blob.filename.to_s).delete(".").downcase.presence }
                             .uniq.sort
  end

  def recordings_of_file_type(children, extension)
    uploads = Upload.where(id: children.where(recordable_type: "Upload").select(:recordable_id))
    ids = ActiveStorage::Attachment.where(record_type: "Upload", record_id: uploads.select(:id), name: "file")
                                   .includes(:blob)
                                   .select { |a| File.extname(a.blob.filename.to_s).delete(".").downcase == extension }
                                   .map(&:record_id)
    children.where(recordable_type: "Upload", recordable_id: ids).select(:id)
  end

  def sort_scope(scope) = VaultOrdering.apply(scope, @sort)
end
