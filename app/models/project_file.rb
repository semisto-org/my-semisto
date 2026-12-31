# v2 : la page d'un fichier d'un coffre « Docs & fichiers »
# (`UploadsController#show` en v1), pour l'app React.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet arrive déjà résolu dans `Project.openable_by` de SON hub ;
#   · le fichier doit vivre sous un coffre VISIBLE du projet
#     (`ProjectVaults#rattache?`), hors corbeille : un fichier glissé DANS un
#     document (parent Document) n'a pas de page ici ;
#   · renommer, annoter et remplacer sont offerts à qui écrit dans le projet,
#     comme en v1 (pas de garde d'auteur).
#
# Les liens de fichier sont signés et expirent (`FileDownload::TTL`) : ils
# s'ouvrent sans jeton ni session, et se renouvellent à chaque lecture.
class ProjectFile
  include RecordingThread

  attr_reader :user, :project, :hub, :file

  def initialize(user, project, hub, upload_id)
    @user = user
    @project = project
    @hub = hub
    @file = Recording.where(bucket: project, recordable_type: "Upload").where.not(status: "trashed")
                        .includes(:creator, recordable: [ :rich_text_notes, { file_attachment: :blob } ]).find(upload_id)
    raise ActiveRecord::RecordNotFound unless ProjectVaults.new(project, hub).attached?(@file)
  end

  def as_json(*)
    writable = project.writable_by?(user)
    upload = file.recordable
    blob = upload.file.attached? ? upload.file.blob : nil
    previous, following = neighbours
    {
      project: {
        id: project.id, name: project.name, hub_id: project.hub_id,
        archived: project.status == "archived", writable: writable
      },
      folder: { id: folder.id, title: folder.title },
      file: {
        id: file.id,
        title: file.title,
        status: file.status,
        author: person(file.creator),
        created_at: file.created_at.iso8601,
        caption: upload.caption.presence,
        notes_html: html(upload.notes, "h1" => "h2"),
        file: blob && signed_file(blob),
        transcribable: upload.transcribable_media?
      },
      versions: versions,
      neighbours: { previous: neighbour_of(previous), following: neighbour_of(following) },
      **thread(file, user),
      edit: (writable ? { notes_editable: notes_editable?, notes_source_html: (html_source_with_attachments(upload.notes) if notes_editable?) } : nil)
    }
  end

  # La même règle garde le PATCH (`my_project_uploads#update`).
  def notes_editable? = editable_source_with_attachments?(file.recordable.notes)

  private

  def folder = @folder ||= Recording.find(file.parent_id)

  # Le lien de téléchargement signé, plus un lien « inline » pour l'aperçu
  # (image, PDF, audio, vidéo), signé et borné de la même façon.
  def signed_file(blob)
    charge = FileDownload.payload(blob)
    options = ActiveStorage::Current.url_options
    preview = if options.present?
               Rails.application.routes.url_helpers.rails_blob_url(blob, expires_at: Time.zone.parse(charge[:expires_at]),
                                                                         disposition: "inline", **options)
    end
    charge.merge(preview_url: preview)
  end

  # « Voir toutes les versions » : les fichiers remplacés, le plus récent
  # d'abord, chacun avec son lien signé.
  def versions
    file.recordable.upload_versions.includes(:author, file_attachment: :blob).map do |v|
      {
        id: v.id,
        filename: v.filename.presence,
        author: person(v.author),
        created_at: v.created_at.iso8601,
        file: v.file.attached? ? FileDownload.payload(v.file.blob) : nil
      }
    end
  end

  # #970 : les fichiers voisins du même dossier, dans l'ordre de la v1
  # (`VaultOrdering`) ; la flèche s'arrête au bord du dossier.
  def neighbours
    siblings = VaultOrdering.apply(folder.children.active.where(recordable_type: "Upload")).to_a
    rank = siblings.index { |r| r.id == file.id }
    return [ nil, nil ] unless rank

    [ (siblings[rank - 1] if rank.positive?), siblings[rank + 1] ]
  end

  def neighbour_of(r) = r && { id: r.id, title: r.title }
end
