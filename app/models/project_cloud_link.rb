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

  attr_reader :user, :projet, :hub, :lien

  def initialize(user, project, hub, link_id)
    @user = user
    @projet = project
    @hub = hub
    @lien = Recording.where(bucket: project, recordable_type: "CloudLink").where.not(status: "trashed")
                     .includes(:creator, recordable: :rich_text_notes).find(link_id)
    raise ActiveRecord::RecordNotFound unless ProjectVaults.new(project, hub).attached?(@lien)
  end

  # Les services proposés au formulaire (création et modification), dans
  # l'ordre de la v1. « Déduit de l'adresse » est l'absence de choix.
  def self.services
    CloudLink::SERVICES.map { |key, config| { cle: key, libelle: config[:label] || I18n.t("ui.cloud_service_other") } }
  end

  def as_json(*)
    writable = projet.writable_by?(user)
    link = lien.recordable
    {
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        archived: projet.status == "archived", writable: writable
      },
      dossier: { id: dossier.id, title: dossier.title },
      lien: {
        id: lien.id,
        title: lien.title,
        status: lien.status,
        auteur: personne(lien.creator),
        created_at: lien.created_at.iso8601,
        url: link.url,
        url_sure: UrlWeb.sure(link.url),
        service: link.service.presence,
        service_effectif: link.effective_service,
        service_libelle: link.service_label,
        notes_html: html(link.notes, "h1" => "h2")
      },
      **fil(lien, user),
      edit: (writable ? { notes_editable: notes_editable?, notes_source_html: (html_source_with_attachments(link.notes) if notes_editable?), services: self.class.services } : nil)
    }
  end

  # La même règle garde le PATCH (`my_project_cloud_links#update`).
  def notes_editable? = editable_source_with_attachments?(lien.recordable.notes)

  private

  def dossier = @dossier ||= Recording.find(lien.parent_id)
end
