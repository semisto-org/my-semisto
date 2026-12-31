# v2 : la page d'un lien cloud d'un coffre « Docs & fichiers »
# (`CloudLinksController#show` en v1, ISC-152), pour l'app React.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet arrive déjà résolu dans `Project.openable_by` de SON hub ;
#   · le lien doit vivre sous un coffre VISIBLE du projet
#     (`ProjectVaults#rattache?`), hors corbeille ;
#   · le modifier est offert à qui écrit dans le projet, comme en v1.
#
# L'adresse n'est rendue cliquable (`url_sure`) que si elle est http(s) : une
# ligne ancienne en texte libre reste du texte, comme à l'écran v1 (`web_link`).
class ProjectCloudLink
  include RecordingThread

  attr_reader :user, :project, :hub, :link

  def initialize(user, project, hub, link_id)
    @user = user
    @project = project
    @hub = hub
    @link = Recording.where(bucket: project, recordable_type: "CloudLink").where.not(status: "trashed")
                     .includes(:creator, recordable: :rich_text_notes).find(link_id)
    raise ActiveRecord::RecordNotFound unless ProjectVaults.new(project, hub).attached?(@link)
  end

  # Les services proposés au formulaire (création et modification), dans
  # l'ordre de la v1. « Déduit de l'adresse » est l'absence de choix.
  def self.services
    CloudLink::SERVICES.map { |key, config| { key: key, label: config[:label] || I18n.t("ui.cloud_service_other") } }
  end

  def as_json(*)
    writable = project.writable_by?(user)
    cloud = link.recordable
    {
      project: {
        id: project.id, name: project.name, hub_id: project.hub_id,
        archived: project.status == "archived", writable: writable
      },
      folder: { id: folder.id, title: folder.title },
      link: {
        id: link.id,
        title: link.title,
        status: link.status,
        author: person(link.creator),
        created_at: link.created_at.iso8601,
        url: cloud.url,
        url_sure: UrlWeb.sure(cloud.url),
        service: cloud.service.presence,
        effective_service: cloud.effective_service,
        service_label: cloud.service_label,
        notes_html: html(cloud.notes, "h1" => "h2")
      },
      **thread(link, user),
      edit: (writable ? { notes_editable: notes_editable?, notes_source_html: (html_source_with_attachments(cloud.notes) if notes_editable?), services: self.class.services } : nil)
    }
  end

  # La même règle garde le PATCH (`my_project_cloud_links#update`).
  def notes_editable? = editable_source_with_attachments?(link.recordable.notes)

  private

  def folder = @folder ||= Recording.find(link.parent_id)
end
