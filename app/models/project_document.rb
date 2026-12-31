# v2 : la page d'un document d'un coffre « Docs & fichiers »
# (`DocumentsController#show` en v1), pour l'app React.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet arrive déjà résolu dans `Project.openable_by` de SON hub (le
#     contrôleur, comme les autres onglets) ;
#   · le document doit vivre sous un coffre VISIBLE du projet
#     (`ProjectVaults#rattache?`), hors corbeille ;
#   · « Modifier » est offert là où la v1 l'offre : à qui écrit dans le projet
#     (`Project#writable_by?` ; un document se corrige à plusieurs, sans garde
#     d'auteur). L'écriture elle-même lève `ProjectWriteGuarded` au modèle.
class ProjectDocument
  include RecordingThread

  attr_reader :user, :project, :hub, :document

  def initialize(user, project, hub, document_id)
    @user = user
    @project = project
    @hub = hub
    @document = Recording.where(bucket: project, recordable_type: "Document").where.not(status: "trashed")
                         .includes(:creator, recordable: :rich_text_body).find(document_id)
    raise ActiveRecord::RecordNotFound unless ProjectVaults.new(project, hub).attached?(@document)
  end

  def as_json(*)
    writable = project.writable_by?(user)
    doc = document.recordable
    {
      project: {
        id: project.id, name: project.name, hub_id: project.hub_id,
        archived: project.status == "archived", writable: writable
      },
      folder: { id: folder.id, title: folder.title },
      document: {
        id: document.id,
        title: document.title,
        status: document.status,
        author: person(document.creator),
        created_at: document.created_at.iso8601,
        body_html: html(doc.body, "h1" => "h2"),
        voice_note: RecordingThread.voice_note(doc.voice_note)
      },
      versions: versions,
      **thread(document, user),
      edit: (writable ? { body_editable: body_editable?, body_source_html: (html_source_with_attachments(doc.body) if body_editable?) } : nil)
    }
  end

  # La même règle garde le PATCH (`my_project_documents#update`).
  def body_editable? = editable_source_with_attachments?(document.recordable.body)

  private

  def folder = @folder ||= Recording.find(document.parent_id)

  # L'historique de la v1 : chaque version d'avant une correction, la plus
  # récente d'abord, son corps assaini comme à l'écran (`sanitize`).
  def versions
    document.recordable.document_versions.includes(:author).order(created_at: :desc).map do |v|
      {
        id: v.id,
        author: person(v.author),
        created_at: v.created_at.iso8601,
        body_html: ActionController::Base.helpers.sanitize(v.body.to_s)
      }
    end
  end
end
