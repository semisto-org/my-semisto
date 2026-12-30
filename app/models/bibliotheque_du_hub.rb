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

    folder = Recording.where(bucket: library, recordable_type: "Vault").where.not(status: "trashed").find(id)
    raise ActiveRecord::RecordNotFound unless Bibliotheque.peut_voir_dossier?(user, folder)

    folder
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

  def enfants(folder)
    VaultOrdering.apply(folder.children.active.includes(:creator)).select { |r| Bibliotheque.peut_voir?(user, r) }
  end

  # Ce que contient chaque sous-dossier, pour sa tuile (« 3 dossiers · 12 fichiers »,
  # « Vide ») : les sous-dossiers que la personne voit, et tout le reste. Une requête.
  def contenus(folders)
    ids = folders.map(&:id)
    return {} if ids.empty?

    visible = Recording.where(parent_id: ids, recordable_type: "Vault").active.to_a
                        .select { |r| Bibliotheque.peut_voir_dossier?(user, r) }
                        .group_by(&:parent_id).transform_values(&:size)
    files = Recording.where(parent_id: ids).where.not(recordable_type: "Vault").active.group(:parent_id).count
    ids.index_with { |id| { folders: visible[id] || 0, files: files[id] || 0 } }
  end

  RECHERCHE_MAX = 100

  # Chercher par nom dans un dossier et tous ses sous-dossiers que la personne
  # voit. Hors des dossiers (Tâches, Discussions du collectif), rien n'est trouvé.
  def recherche(term, folder)
    term = term.to_s.strip
    return [] if term.length < 2

    tree = arbre_des_dossiers
    titles = tree.to_h { |d| [ d[:id], d[:title] ] }
    under = sous_arbre(tree, folder.id)
    reason = "%#{ActiveRecord::Base.sanitize_sql_like(term)}%"
    found = Recording.where(bucket: library, parent_id: under).active
                       .where("recordings.title ILIKE ?", reason)
                       .includes(:creator).order(updated_at: :desc).limit(RECHERCHE_MAX).to_a
    accounts = contenus(found.select { |r| r.recordable_type == "Vault" })
    parents = tree.to_h { |d| [ d[:id], d ] }
    found.map do |r|
      at = parents[r.parent_id]
      as_json_item(r, contenu: accounts[r.id]).merge(
        folder: { id: r.parent_id, title: titles[r.parent_id], path: at ? at[:path] : [] }
      )
    end
  end

  def as_json_dossier(folder)
    {
      id: folder.id,
      title: folder.title,
      root: folder.id == library.root_recording_id,
      writable: Bibliotheque.peut_ecrire?(user, folder),
      groups: VaultGroupGrant.where(recording_id: folder.id).includes(:group).map { |g|
        { id: g.group_id, name: g.group.name }
      },
      # La restriction d'un ancêtre vaut aussi ici : le dossier ne peut pas rouvrir
      # ce qu'un parent a fermé. Le plus proche des ancêtres restreints suffit à le dire.
      inherited_restriction: restriction_heritee(folder),
      breadcrumb: fil_dariane(folder),
      archive: archive_json(folder),
      items: items_du_dossier(folder)
    }
  end

  # Le zip demandé sur ce dossier (« Télécharger » une sélection) : en préparation, puis prêt.
  def archive_json(folder)
    view = folder.recordable
    if view.archive.attached?
      blob = view.archive.blob
      { state: "ready", filename: blob.filename.to_s, byte_size: blob.byte_size, created_at: blob.created_at.iso8601,
        url: Rails.application.routes.url_helpers.rails_blob_path(blob, disposition: "attachment", only_path: true) }
    elsif view.archive_requested_at && view.archive_requested_at > 1.hour.ago
      { state: "preparing" }
    end
  end

  def items_du_dossier(folder)
    list = enfants(folder)
    accounts = contenus(list.select { |r| r.recordable_type == "Vault" })
    list.map { |r| as_json_item(r, contenu: accounts[r.id]) }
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
    folder = recording.parent
    path = fil_dariane(folder)
    groups = VaultGroupGrant.where(recording_id: folder.id).includes(:group).map { |g| { id: g.group_id, name: g.group.name } }
    access = groups.any? ? { folder: { id: folder.id, title: folder.title }, groups: groups } : restriction_heritee(folder)
    neighbours = enfants(folder).reject { |r| r.recordable_type == "Vault" }
                              .sort_by { |r| [ I18n.transliterate(r.title.to_s).downcase, r.id ] }
    rank = neighbours.index { |r| r.id == recording.id }
    neighbour = ->(r) { r && { id: r.id, title: r.title, type: r.recordable_type.underscore } }
    {
      created_at: recording.created_at.iso8601,
      creator: recording.creator && { id: recording.creator.id, name: recording.creator.display_name },
      folder: { id: folder.id, title: folder.title, path: path[0..-2].map { _1[:title] } },
      breadcrumb: path,
      access: access,
      previous: neighbour.call(rank && rank.positive? ? neighbours[rank - 1] : nil),
      next: neighbour.call(rank ? neighbours[rank + 1] : nil),
      position: rank && { index: rank + 1, total: neighbours.size }
    }
  end

  # La corbeille de la Bibliothèque : ce qui a été jeté des dossiers que la
  # personne voit. Un élément jeté AVEC son dossier ne se liste pas à part : il
  # revient avec lui.
  def corbeille
    discarded = Recording.where(bucket: library, recordable_type: TYPES_RANGES, status: "trashed")
                     .includes(:creator, :parent).order(trashed_at: :desc).limit(500).to_a
    ids = discarded.to_set(&:id)
    discarded.reject { |r| ids.include?(r.parent_id) || r.parent&.status == "trashed" }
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
    root = library.root_recording
    active = Recording.where(bucket: library, recordable_type: "Vault").where.not(status: "trashed")
                      .select(:id, :parent_id, :title, :position, :recordable_id, :recordable_type).to_a
    by_parent = active.group_by(&:parent_id)
    my_groups = GroupMembership.where(user_id: user.id).pluck(:group_id).to_set
    grants = VaultGroupGrant.where(recording_id: active.map(&:id)).pluck(:recording_id, :group_id)
                            .group_by(&:first).transform_values { |l| l.map(&:last) }
    files = Recording.where(parent_id: active.map(&:id)).where.not(recordable_type: "Vault").active
                        .group(:parent_id).count

    list = []
    visit = lambda do |node, path|
      groups = grants[node.id]
      return if groups.present? && groups.none? { |g| my_groups.include?(g) }

      list << { id: node.id, title: node.title, path: path, root: node.id == root.id,
                 restricted: grants.key?(node.id), parent_id: node.id == root.id ? nil : node.parent_id,
                 files_count: files[node.id] || 0 }
      children = (by_parent[node.id] || []).sort_by { |r| [ r.position || Float::INFINITY, r.title.to_s.downcase, r.id ] }
      children.each { |e| visit.call(e, path + [ node.title ]) }
    end
    visit.call(root, [])
    list
  end

  # Les groupes du hub, pour restreindre un dossier ; `member` dit si la
  # personne en fait partie (elle ne peut pas se fermer la porte à elle-même).
  def groupes_du_hub
    my_groups = GroupMembership.where(user_id: user.id).pluck(:group_id).to_set
    accounts = GroupMembership.joins(:group).where(groups: { hub_id: hub.id }).group(:group_id).count
    hub.groups.order(:name).map do |g|
      { id: g.id, name: g.name, members_count: accounts[g.id] || 0, member: my_groups.include?(g.id) }
    end
  end

  private

  # Le dossier et tous ses descendants visibles, d'après l'arbre déjà filtré.
  def sous_arbre(tree, id)
    by_parent = tree.group_by { |d| d[:parent_id] }
    known = tree.to_set { |d| d[:id] }
    ids = []
    stack = [ id ]
    while (current = stack.pop)
      next unless known.include?(current)

      ids << current
      stack.concat((by_parent[current] || []).map { |d| d[:id] })
    end
    ids
  end

  def restriction_heritee(folder)
    current = folder.parent
    while current&.recordable_type == "Vault"
      groups = VaultGroupGrant.where(recording_id: current.id).includes(:group).map { |g| { id: g.group_id, name: g.group.name } }
      return { folder: { id: current.id, title: current.title }, groups: groups } if groups.any?

      current = current.parent
    end
    nil
  end

  def fil_dariane(folder)
    chain = []
    current = folder
    while current
      chain.unshift({ id: current.id, title: current.title })
      break if current.id == library.root_recording_id
      current = current.parent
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
