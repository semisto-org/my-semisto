# frozen_string_literal: true

# Liste et sérialisation de la Bibliothèque d'un hub pour l'API v2.
class BibliothequeDuHub
  include FilDuRecording

  THUMBNAIL = { resize_to_fill: [ 176, 176 ], saver: { quality: 80 } }.freeze
  # Ce qui se range dans les dossiers : ce qu'on renomme, déplace et jette.
  TYPES_RANGES = %w[Vault Upload Document CloudLink].freeze
  SELECTION_MAX = 200

  attr_reader :hub, :user, :library

  def initialize(user, hub)
    @user = user
    @hub = hub
    @library = Library.ensure_for!(hub, creator: user)
    raise ActiveRecord::RecordNotFound if @library.nil?
  end

  def dossier!(id = nil)
    return library.root_recording if id.blank?

    dossier = Recording.where(bucket: library, recordable_type: "Vault").where.not(status: "trashed").find(id)
    raise ActiveRecord::RecordNotFound unless Bibliotheque.peut_voir_dossier?(user, dossier)

    dossier
  end

  def element!(id, types:)
    recording = Recording.where(bucket: library, recordable_type: Array(types)).where.not(status: "trashed").find(id)
    raise ActiveRecord::RecordNotFound unless Bibliotheque.peut_voir?(user, recording)

    recording
  end

  # Une sélection d'éléments des dossiers, relue dans la Bibliothèque : seuls ceux
  # que la personne voit et peut modifier en font partie, jamais la racine.
  def selection!(ids, statut: "active")
    ids = Array(ids).compact_blank.map(&:to_i).uniq.first(SELECTION_MAX)
    raise ActionController::ParameterMissing, :ids if ids.empty?

    Recording.where(bucket: library, id: ids, recordable_type: TYPES_RANGES, status: statut)
             .where.not(id: library.root_recording_id).includes(:creator).to_a
             .select { |r| Bibliotheque.dans_les_dossiers?(r) && Bibliotheque.peut_ecrire?(user, r) }
  end

  def enfants(dossier)
    VaultOrdering.apply(dossier.children.active.includes(:creator)).select { |r| Bibliotheque.peut_voir?(user, r) }
  end

  # Ce que contient chaque sous-dossier, pour sa tuile (« 3 dossiers · 12 fichiers »,
  # « Vide ») : les sous-dossiers que la personne voit, et tout le reste. Une requête.
  def contenus(dossiers)
    ids = dossiers.map(&:id)
    return {} if ids.empty?

    visibles = Recording.where(parent_id: ids, recordable_type: "Vault").active.to_a
                        .select { |r| Bibliotheque.peut_voir_dossier?(user, r) }
                        .group_by(&:parent_id).transform_values(&:size)
    fichiers = Recording.where(parent_id: ids).where.not(recordable_type: "Vault").active.group(:parent_id).count
    ids.index_with { |id| { folders: visibles[id] || 0, files: fichiers[id] || 0 } }
  end

  RECHERCHE_MAX = 100

  # Chercher par nom dans un dossier et tous ses sous-dossiers que la personne
  # voit. Hors des dossiers (Tâches, Discussions du collectif), rien n'est trouvé.
  def recherche(terme, dossier)
    terme = terme.to_s.strip
    return [] if terme.length < 2

    arbre = arbre_des_dossiers
    titres = arbre.to_h { |d| [ d[:id], d[:title] ] }
    sous = sous_arbre(arbre, dossier.id)
    motif = "%#{ActiveRecord::Base.sanitize_sql_like(terme)}%"
    trouves = Recording.where(bucket: library, parent_id: sous).active
                       .where("recordings.title ILIKE ?", motif)
                       .includes(:creator).order(updated_at: :desc).limit(RECHERCHE_MAX).to_a
    comptes = contenus(trouves.select { |r| r.recordable_type == "Vault" })
    parents = arbre.to_h { |d| [ d[:id], d ] }
    trouves.map do |r|
      chez = parents[r.parent_id]
      as_json_item(r, contenu: comptes[r.id]).merge(
        folder: { id: r.parent_id, title: titres[r.parent_id], path: chez ? chez[:path] : [] }
      )
    end
  end

  def as_json_dossier(dossier)
    {
      id: dossier.id,
      title: dossier.title,
      root: dossier.id == library.root_recording_id,
      writable: Bibliotheque.peut_ecrire?(user, dossier),
      groups: VaultGroupGrant.where(recording_id: dossier.id).includes(:group).map { |g|
        { id: g.group_id, name: g.group.name }
      },
      # La restriction d'un ancêtre vaut aussi ici : le dossier ne peut pas rouvrir
      # ce qu'un parent a fermé. Le plus proche des ancêtres restreints suffit à le dire.
      inherited_restriction: restriction_heritee(dossier),
      breadcrumb: fil_dariane(dossier),
      archive: archive_json(dossier),
      items: items_du_dossier(dossier)
    }
  end

  # Le zip demandé sur ce dossier (« Télécharger » une sélection) : en préparation, puis prêt.
  def archive_json(dossier)
    vue = dossier.recordable
    if vue.archive.attached?
      blob = vue.archive.blob
      { state: "ready", filename: blob.filename.to_s, byte_size: blob.byte_size, created_at: blob.created_at.iso8601,
        url: Rails.application.routes.url_helpers.rails_blob_path(blob, disposition: "attachment", only_path: true) }
    elsif vue.archive_requested_at && vue.archive_requested_at > 1.hour.ago
      { state: "preparing" }
    end
  end

  def items_du_dossier(dossier)
    liste = enfants(dossier)
    comptes = contenus(liste.select { |r| r.recordable_type == "Vault" })
    liste.map { |r| as_json_item(r, contenu: comptes[r.id]) }
  end

  def as_json_item(recording, contenu: nil)
    base = {
      id: recording.id,
      title: recording.title,
      type: recording.recordable_type.underscore,
      created_at: recording.created_at.iso8601,
      updated_at: recording.updated_at.iso8601,
      creator: recording.creator && { id: recording.creator.id, name: recording.creator.display_name }
    }
    case recording.recordable_type
    when "Vault"
      base.merge(color: recording.recordable.color, restricted: VaultGroupGrant.exists?(recording_id: recording.id),
                 contents: contenu || contenus([ recording ])[recording.id])
    when "Upload"
      base.merge(file: fichier_json(recording.recordable))
    when "CloudLink"
      link = recording.recordable
      base.merge(url: link.url, service: link.service.presence || CloudLink.detect_service(link.url))
    when "Document"
      base.merge(excerpt: recording.recordable.body&.to_plain_text.to_s.truncate(160))
    else
      base
    end
  end

  def as_json_document(recording)
    doc = recording.recordable
    {
      id: recording.id,
      # Recordable id for CollabDocChannel (subject_type: "Document").
      subject_id: doc.id,
      title: recording.title,
      body_html: doc.body&.body&.to_s,
      updated_at: recording.updated_at.iso8601,
      writable: Bibliotheque.peut_ecrire?(user, recording),
      parent_id: recording.parent_id,
      **fiche(recording),
      **fil(recording, user)
    }
  end

  def as_json_upload(recording)
    upload = recording.recordable
    {
      versions: upload.upload_versions.includes(:author, file_attachment: :blob).map { |v|
        { id: v.id, filename: v.filename, created_at: v.created_at.iso8601, author: v.author&.display_name,
          byte_size: v.file.attached? ? v.file.blob.byte_size : nil,
          download_url: v.file.attached? ? FileDownload.payload(v.file.blob)[:download_url] : nil }
      },
      pdf_conversion: { available: upload.convertible_to_pdf?, state: upload.pdf_conversion_state },
      id: recording.id,
      title: recording.title,
      caption: upload.caption,
      file: fichier_json(upload),
      writable: Bibliotheque.peut_ecrire?(user, recording),
      parent_id: recording.parent_id,
      **fiche(recording),
      **fil(recording, user)
    }
  end

  def as_json_cloud_link(recording)
    link = recording.recordable
    {
      id: recording.id,
      title: recording.title,
      url: link.url,
      service: link.service.presence || CloudLink.detect_service(link.url),
      notes_html: link.notes&.body&.to_s,
      writable: Bibliotheque.peut_ecrire?(user, recording),
      parent_id: recording.parent_id,
      **fiche(recording),
      **fil(recording, user)
    }
  end

  # La fiche d'un élément (le panneau « Détails » de Claudy) : où il vit, qui
  # l'a ajouté, qui le voit, et ses voisins dans le dossier pour passer de l'un
  # à l'autre (dans l'ordre par nom de la liste).
  def fiche(recording)
    dossier = recording.parent
    chemin = fil_dariane(dossier)
    groupes = VaultGroupGrant.where(recording_id: dossier.id).includes(:group).map { |g| { id: g.group_id, name: g.group.name } }
    acces = groupes.any? ? { folder: { id: dossier.id, title: dossier.title }, groups: groupes } : restriction_heritee(dossier)
    voisins = enfants(dossier).reject { |r| r.recordable_type == "Vault" }
                              .sort_by { |r| [ I18n.transliterate(r.title.to_s).downcase, r.id ] }
    rang = voisins.index { |r| r.id == recording.id }
    voisin = ->(r) { r && { id: r.id, title: r.title, type: r.recordable_type.underscore } }
    {
      created_at: recording.created_at.iso8601,
      creator: recording.creator && { id: recording.creator.id, name: recording.creator.display_name },
      folder: { id: dossier.id, title: dossier.title, path: chemin[0..-2].map { _1[:title] } },
      breadcrumb: chemin,
      access: acces,
      previous: voisin.call(rang && rang.positive? ? voisins[rang - 1] : nil),
      next: voisin.call(rang ? voisins[rang + 1] : nil),
      position: rang && { index: rang + 1, total: voisins.size }
    }
  end

  # La corbeille de la Bibliothèque : ce qui a été jeté des dossiers que la
  # personne voit. Un élément jeté AVEC son dossier ne se liste pas à part : il
  # revient avec lui.
  def corbeille
    jetes = Recording.where(bucket: library, recordable_type: TYPES_RANGES, status: "trashed")
                     .includes(:creator, :parent).order(trashed_at: :desc).limit(500).to_a
    ids = jetes.to_set(&:id)
    jetes.reject { |r| ids.include?(r.parent_id) || r.parent&.status == "trashed" }
         .select { |r| Bibliotheque.dans_les_dossiers?(r) && Bibliotheque.peut_voir?(user, r) }
         .map do |r|
           as_json_item(r).merge(trashed_at: r.trashed_at&.iso8601,
                                 folder: { id: r.parent_id, title: r.parent&.title, path: fil_dariane(r.parent)[0..-2].map { _1[:title] } })
         end
  end

  # Tous les dossiers que la personne voit (donc où elle range), à plat, dans
  # l'ordre de l'arbre : la racine, puis chaque dossier suivi de ses enfants.
  # `path` nomme les dossiers au-dessus, pour un choix lisible dans une liste.
  def arbre_des_dossiers
    racine = library.root_recording
    actifs = Recording.where(bucket: library, recordable_type: "Vault").where.not(status: "trashed")
                      .select(:id, :parent_id, :title, :position, :recordable_id, :recordable_type).to_a
    par_parent = actifs.group_by(&:parent_id)
    mes_groupes = GroupMembership.where(user_id: user.id).pluck(:group_id).to_set
    grants = VaultGroupGrant.where(recording_id: actifs.map(&:id)).pluck(:recording_id, :group_id)
                            .group_by(&:first).transform_values { |l| l.map(&:last) }
    fichiers = Recording.where(parent_id: actifs.map(&:id)).where.not(recordable_type: "Vault").active
                        .group(:parent_id).count

    liste = []
    visiter = lambda do |noeud, chemin|
      groupes = grants[noeud.id]
      return if groupes.present? && groupes.none? { |g| mes_groupes.include?(g) }

      liste << { id: noeud.id, title: noeud.title, path: chemin, root: noeud.id == racine.id,
                 restricted: grants.key?(noeud.id), parent_id: noeud.id == racine.id ? nil : noeud.parent_id,
                 files_count: fichiers[noeud.id] || 0 }
      enfants = (par_parent[noeud.id] || []).sort_by { |r| [ r.position || Float::INFINITY, r.title.to_s.downcase, r.id ] }
      enfants.each { |e| visiter.call(e, chemin + [ noeud.title ]) }
    end
    visiter.call(racine, [])
    liste
  end

  # Les groupes du hub, pour restreindre un dossier ; `member` dit si la
  # personne en fait partie (elle ne peut pas se fermer la porte à elle-même).
  def groupes_du_hub
    mes_groupes = GroupMembership.where(user_id: user.id).pluck(:group_id).to_set
    comptes = GroupMembership.joins(:group).where(groups: { hub_id: hub.id }).group(:group_id).count
    hub.groups.order(:name).map do |g|
      { id: g.id, name: g.name, members_count: comptes[g.id] || 0, member: mes_groupes.include?(g.id) }
    end
  end

  private

  # Le dossier et tous ses descendants visibles, d'après l'arbre déjà filtré.
  def sous_arbre(arbre, id)
    par_parent = arbre.group_by { |d| d[:parent_id] }
    connus = arbre.to_set { |d| d[:id] }
    ids = []
    pile = [ id ]
    while (courant = pile.pop)
      next unless connus.include?(courant)

      ids << courant
      pile.concat((par_parent[courant] || []).map { |d| d[:id] })
    end
    ids
  end

  def restriction_heritee(dossier)
    courant = dossier.parent
    while courant&.recordable_type == "Vault"
      groupes = VaultGroupGrant.where(recording_id: courant.id).includes(:group).map { |g| { id: g.group_id, name: g.group.name } }
      return { folder: { id: courant.id, title: courant.title }, groups: groupes } if groupes.any?

      courant = courant.parent
    end
    nil
  end

  def fil_dariane(dossier)
    chain = []
    courant = dossier
    while courant
      chain.unshift({ id: courant.id, title: courant.title })
      break if courant.id == library.root_recording_id
      courant = courant.parent
    end
    chain
  end

  def fichier_json(upload)
    return nil unless upload.file.attached?

    blob = upload.file.blob
    charge = FileDownload.payload(blob)
    options = ActiveStorage::Current.url_options
    preview = if options.present?
                Rails.application.routes.url_helpers.rails_blob_url(
                  blob, expires_at: Time.zone.parse(charge[:expires_at]), disposition: "inline", **options
                )
    end
    thumb = vignette_url(upload.file)
    charge.merge(preview_url: preview, thumbnail_url: thumb, content_type: blob.content_type)
  end

  def vignette_url(attachment)
    return nil unless attachment.attached? && attachment.representable?
    return nil unless attachment.blob.service.exist?(attachment.blob.key)

    options = ActiveStorage::Current.url_options
    return nil if options.blank?

    Rails.application.routes.url_helpers.rails_representation_url(
      attachment.representation(THUMBNAIL), **options
    )
  rescue StandardError
    nil
  end
end
