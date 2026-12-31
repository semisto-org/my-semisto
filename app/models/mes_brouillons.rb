# v2 : « Mes brouillons », tous hubs fusionnés (la couche perso n'a pas de hub
# courant ; chaque ligne porte le sien). La liste de `drafts#index` en v1, hub
# par hub : mes brouillons de message et de document, le plus récent d'abord.
#
# Chaque brouillon dit où le reprendre (`url`) :
#   · dans le composeur React de son genre quand il en a un, c'est-à-dire quand
#     sa destination (tableau ou dossier) est dans un projet que la v2 ouvre
#     (`AccueilDuProjet.trouver`) : « Nouveau message » ou « Nouveau document »
#     rouvert sur le brouillon (`draft_id`, `RepriseDeBrouillon`) ;
#     Il faut aussi que l'éditeur React sache relire son corps (`EditeurRiche`) ;
#   · sinon dans l'éditeur v1 de son hub (`/open/draft/:id`), qui sait
#     aussi redemander un tableau à un brouillon d'avant #787.
class MesBrouillons
  EXTRAIT_MAX = 120

  attr_reader :user

  def initialize(user)
    @user = user
  end

  def as_json(*)
    hubs = user.memberships.includes(:hub).map(&:hub)
    drafts = user.drafts.where(hub_id: hubs.map(&:id)).with_rich_text_body
                 .includes(message_board_recording: :bucket, vault_recording: :bucket)
                 .order(updated_at: :desc, id: :desc).to_a
    { hubs: hubs.map { |h| { id: h.id, name: h.name } }, brouillons: drafts.map { |d| ligne(d) } }
  end

  # L'adresse React qui rouvre ce brouillon (sans `/app`), ou nil s'il reste en
  # v1 : écran v1 `drafts#edit` et `/open/draft/:id` y redirigent.
  def self.adresse_v2(user, draft)
    new(user).send(:adresse_v2, draft)
  end

  private

  # Un corps que l'éditeur React ne sait pas relire (pièce qui n'est pas un
  # fichier, filet, surlignage, h5…) reste dans l'éditeur v1 : l'éditeur le
  # dépouillerait. Les fichiers joints, eux, traversent l'éditeur.
  def adresse_v2(draft)
    return nil unless EditeurRiche.relisible?(draft.body)

    target = draft.destination
    # Sans destination (« Nouveau brouillon », ou d'avant #787) : la page libre,
    # qui l'écrit et le range dans un projet. Elle dit son hub : une personne de
    # plusieurs hubs n'a pas de « hub par défaut » pour ce brouillon.
    return "/drafts/#{draft.id}?hub=#{draft.hub_id}" if target.nil?

    project = target.bucket
    return nil unless project.is_a?(Project) && target.status == "active" && AccueilDuProjet.trouver(user, project.id).present?

    url_v2(draft, project, target)
  end

  def ligne(draft)
    target = draft.destination
    project = target&.bucket
    address = adresse_v2(draft)
    v2 = address.present?
    {
      id: draft.id, kind: draft.kind, title: draft.title.presence, hub_id: draft.hub_id,
      extrait: draft.body.to_plain_text.to_s.squish.truncate(EXTRAIT_MAX).presence,
      publish_at: draft.publish_at&.iso8601, scheduled: draft.scheduled?, updated_at: draft.updated_at&.iso8601,
      shared: draft.shared?, share_url: draft.share_path,
      destination: target && { project_id: project&.id, project: project&.name, place: target.title },
      v2: v2 ? true : false,
      url: v2 ? address : "/open/draft/#{draft.id}"
    }
  end

  def url_v2(draft, project, target)
    if draft.document?
      "/projects/#{project.id}/documents/new?folder=#{target.id}&draft=#{draft.id}"
    else
      "/projects/#{project.id}/messages/new?board=#{target.id}&draft=#{draft.id}"
    end
  end
end
