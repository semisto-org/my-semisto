class UploadsController < ApplicationController
  before_action :require_hub

  # ISC-151/152 — the file's own page: preview + metadata + the shared spine,
  # plus the two server affordances already built on the model — "Replace with a
  # new version" (Upload#replace_with!) and "See all versions" (UploadVersion
  # history, newest-first). Fixes the reachable dead link from Everything/spine.
  def show
    @upload = visible_recording!("Upload", params[:id])
    # La page d'un fichier vit dans l'app React (`RedirectionReact`), sauf pour une session Academy, un
    # outil éteint, la corbeille ou un fichier hors d'un coffre visible. `?ancienne=1` garde la page v1 :
    # c'est la porte du seul geste que l'écran React renvoie encore ici : des notes qui portent une pièce que son
    # éditeur ne garde pas. Les fichiers de plus de 100 Mo s'envoient et se remplacent depuis React (envoi
    # direct `project_upload`, jusqu'aux plafonds de `Upload`), ils n'en relèvent plus.
    return if params[:ancienne].blank? && redirige_recording_du_coffre_vers_react(@upload)

    @file = @upload.recordable.file
    @versions = @upload.recordable.upload_versions # already ordered created_at: :desc
    @comments = @upload.comments.includes(:recordable, :creator) # ISC-365
    @previous_upload, @next_upload = voisins(@upload) # #970
  end

  # #816 — renommer le fichier et éditer ses notes. Un fichier téléversé était
  # figé : ni son nom (celui du fichier d'origine, souvent « IMG_4821.jpg »), ni
  # sa légende, ni la moindre note ne pouvaient bouger après coup. Un plan
  # cadastral qui s'appelle « scan0007.pdf » dans le coffre du projet, personne
  # ne le retrouve.
  def update
    recording = visible_recording!("Upload", params[:id])
    fields = params.require(:upload).permit(:title, :caption, :notes)

    Recording.transaction do
      title = fields[:title].to_s.strip
      recording.update!(title: title) if title.present?
      recording.recordable.update!(caption: fields[:caption], notes: fields[:notes])
    end
    recording.record_event!(actor: Current.user, action: "updated")
    redirect_to upload_path(recording), notice: t("flash.uploads.updated")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to upload_path(recording), alert: t("flash.uploads.update_failed", errors: e.record.errors.full_messages.to_sentence)
  end

  # ISC-151 — "Replace with a new version": archive the current blob as an
  # UploadVersion (preserving the history) and swap in the uploaded file.
  def replace
    recording = visible_recording!("Upload", params[:id])
    new_file  = params.require(:upload).require(:file)
    recording.recordable.replace_with!(new_file, author: Current.user)
    recording.record_event!(actor: Current.user, action: "updated")
    redirect_to upload_path(recording), notice: t("flash.uploads.replaced")
  end

  # #815 — PLUSIEURS fichiers d'un coup. Le formulaire n'en acceptait qu'un, et le
  # glisser-déposer n'existait pas : verser dans le coffre les douze photos d'un
  # chantier demandait douze allers-retours dans un menu déplié à chaque fois.
  #
  # Deux entrées, un seul chemin : le champ fichier du menu poste des fichiers
  # (`upload[files][]`), le glisser-déposer poste des `signed_id` d'ActiveStorage
  # déjà téléversés en direct (`upload[signed_ids][]`). `attach` accepte les deux
  # tels quels — il n'y a donc pas deux mécaniques d'upload à tenir.
  def create
    vault = visible_recording!("Vault", params[:vault_id])
    entries = fichiers_recus
    return redirect_to(chemin_retour_coffre(vault), alert: t("flash.uploads.none")) if entries.empty?

    set, failures = deposer(vault, entries)

    # L'ÉCHEC D'UN FICHIER N'AVALE PAS LES AUTRES : onze photos passées et une
    # trop lourde, c'est onze photos posées et un message qui nomme la douzième.
    # Le contraire — tout annuler — ferait recommencer un travail déjà fait.
    if failures.any?
      redirect_to chemin_retour_coffre(vault),
                  alert: t("flash.uploads.partial", ok: set.size, echecs: failures.join(" · "))
    else
      redirect_to chemin_retour_coffre(vault), notice: t("flash.uploads.added_count", count: set.size)
    end
  end

  private

  # #970 — LES VOISINS du même coffre. Un fichier ouvert depuis une liste de
  # vingt se parcourt à la flèche, comme chez eux : on ne remonte pas au coffre
  # entre deux photos d'un chantier.
  #
  # L'ordre vient de `VaultOrdering`, celui-là même que la liste du coffre
  # applique — pas un second tri qui dériverait de son côté. Le voisinage
  # s'arrête au coffre : depuis le dernier fichier d'un dossier, on ne saute pas
  # dans un autre dossier, parce que la flèche promet « la ligne d'à côté ».
  def voisins(upload)
    folder = upload.parent
    return [ nil, nil ] unless folder&.recordable_type == "Vault"

    siblings = VaultOrdering.apply(folder.children.active.where(recordable_type: "Upload")).to_a
    rank = siblings.index { |r| r.id == upload.id }
    return [ nil, nil ] unless rank

    [ (siblings[rank - 1] if rank.positive?), siblings[rank + 1] ]
  end

  # Les fichiers postés, quelle que soit la porte. `Array()` sur un champ unique
  # comme sur un champ multiple : l'ancienne forme `upload[file]` continue de
  # fonctionner, et l'API interne ne change pas de contrat.
  def fichiers_recus
    charge = params.require(:upload)
    (Array(charge[:files]) + Array(charge[:file]) + Array(charge[:signed_ids])).reject(&:blank?)
  end

  def deposer(vault, entries)
    set = []
    failures = []

    entries.each do |entry|
      # Chaque fichier dans SA transaction : un échec ne laisse pas derrière lui
      # un Upload sans fichier, qui occuperait le coffre en promettant un
      # document qu'on ne pourrait jamais ouvrir.
      Recording.transaction do
        recording = Recording.compose!(
          bucket: vault.bucket, creator: Current.user, parent: vault,
          recordable: Upload.new(caption: params[:upload][:caption]), title: nom_de(entry)
        )
        recording.recordable.file.attach(entry)
        recording.recordable.save!
        recording.reload.update!(title: recording.recordable.file.filename.to_s)
        recording.record_event!(actor: Current.user, action: "created")
        set << recording
      end
    rescue Project::ReadOnlyAccess
      # #1170 (ISC-1072) — CE N'EST PAS L'ÉCHEC D'UN FICHIER, C'EST LE REFUS DU
      # GESTE. Avalé par le `rescue StandardError` ci-dessous, il se serait
      # déguisé en « une photo n'est pas passée » et l'écran aurait répondu 302
      # avec une alerte — alors que rien ne pouvait passer, et que la personne
      # doit savoir qu'elle n'écrit pas dans ce projet. Il remonte donc jusqu'au
      # 403 de `ApplicationController`.
      raise
    rescue StandardError => e
      failures << t("flash.uploads.failed_one", name: nom_de(entry), reason: raison(e))
    end

    [ set, failures ]
  end

  # Le nom AVANT attachement : un fichier posté porte son `original_filename`, un
  # `signed_id` ne porte rien tant qu'on ne l'a pas résolu. Le titre définitif est
  # relu du blob après coup — c'est lui qui fait foi.
  def nom_de(entry)
    return entry.original_filename if entry.respond_to?(:original_filename)

    ActiveStorage::Blob.find_signed(entry)&.filename.to_s.presence || t("ui.fichier")
  rescue StandardError
    t("ui.fichier")
  end

  def raison(error)
    return error.record.errors.full_messages.to_sentence if error.respond_to?(:record) && error.record

    error.message.truncate(120)
  end
end
