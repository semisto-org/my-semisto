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

  attr_reader :user, :projet, :hub, :document

  def initialize(user, project, hub, document_id)
    @user = user
    @projet = project
    @hub = hub
    @document = Recording.where(bucket: project, recordable_type: "Document").where.not(status: "trashed")
                         .includes(:creator, recordable: :rich_text_body).find(document_id)
    raise ActiveRecord::RecordNotFound unless ProjectVaults.new(project, hub).attached?(@document)
  end

  def as_json(*)
    writable = projet.writable_by?(user)
    doc = document.recordable
    {
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        archived: projet.status == "archived", writable: writable
      },
      dossier: { id: dossier.id, title: dossier.title },
      document: {
        id: document.id,
        title: document.title,
        status: document.status,
        auteur: personne(document.creator),
        created_at: document.created_at.iso8601,
        body_html: html(doc.body, "h1" => "h2"),
        note_vocale: RecordingThread.note_vocale(doc.voice_note)
      },
      versions: versions,
      **fil(document, user),
      edit: (writable ? { body_editable: body_editable?, body_source_html: (html_source_with_attachments(doc.body) if body_editable?) } : nil)
    }
  end

  # La même règle garde le PATCH (`my_project_documents#update`).
  def body_editable? = editable_source_with_attachments?(document.recordable.body)

  private

  def dossier = @dossier ||= Recording.find(document.parent_id)

  # L'historique de la v1 : chaque version d'avant une correction, la plus
  # récente d'abord, son corps assaini comme à l'écran (`sanitize`).
  def versions
    document.recordable.document_versions.includes(:author).order(created_at: :desc).map do |v|
      {
        id: v.id,
        auteur: personne(v.author),
        created_at: v.created_at.iso8601,
        body_html: ActionController::Base.helpers.sanitize(v.body.to_s)
      }
    end
  end
end
