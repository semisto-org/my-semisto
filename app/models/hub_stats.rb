# ISC-238/241 — agrégats réseau d'un hub, pour l'interface superadmin et l'API
# réseau. **AGRÉGATS SEULEMENT** : uniquement des compteurs et des volumes, JAMAIS
# le contenu d'un hub (aucun titre de recording, aucun nom de contact/membre). C'est
# la borne par construction de la 2ᵉ exception gouvernée à l'isolation stricte.
#
# Ce n'est pas un ActiveRecord : un objet valeur calculé à la volée sur un hub.
class HubStats
  ACTIVITY_WINDOW = 30.days

  attr_reader :hub

  def initialize(hub)
    @hub = hub
  end

  # Membres actifs : les humains rattachés au hub (Nova, membre IA, est exclue).
  def active_members
    hub.memberships.joins(:user).where(users: { kind: "human" }).count
  end

  # Projets actifs (statut « active », hors archivés/corbeille).
  def active_projects
    hub.projects.active.count
  end

  # Recordings créés sur les 30 derniers jours (activité), tous outils confondus.
  def recordings_last_30d
    Recording.in_hub(hub).where(created_at: ACTIVITY_WINDOW.ago..).count
  end

  # Usage Nova cumulé, en jetons (input + output + cache) — pur coût, aucun contenu.
  def nova_tokens
    events = hub.nova_usage_events
    events.sum("input_tokens + output_tokens + cache_creation_input_tokens + cache_read_input_tokens")
  end

  # Stockage ActiveStorage rattaché au hub (v1 : Docs & Files + pièces jointes des
  # pings). Somme des tailles de blobs, en octets — un volume, jamais un contenu.
  def storage_bytes
    upload_ids = Upload.joins(:recording)
                       .where(recordings: { bucket_id: hub.projects.select(:id) })
                       .select(:id)
    version_ids = UploadVersion.where(upload_id: upload_ids).select(:id)
    ping_ids = hub.ping_conversations.select(:id)
    message_ids = PingMessage.where(ping_conversation_id: ping_ids).select(:id)

    blob_bytes("Upload", upload_ids) +
      blob_bytes("UploadVersion", version_ids) +
      blob_bytes("PingConversation", ping_ids) +
      blob_bytes("PingMessage", message_ids)
  end

  # Uniquement des agrégats — sûr à sérialiser tel quel côté réseau (ISC-241).
  def to_h
    {
      active_members: active_members,
      active_projects: active_projects,
      recordings_last_30d: recordings_last_30d,
      nova_tokens: nova_tokens,
      storage_bytes: storage_bytes
    }
  end

  private

  def blob_bytes(record_type, record_ids)
    ActiveStorage::Attachment
      .where(record_type: record_type, record_id: record_ids)
      .joins("INNER JOIN active_storage_blobs ON active_storage_blobs.id = active_storage_attachments.blob_id")
      .sum("active_storage_blobs.byte_size")
  end
end
