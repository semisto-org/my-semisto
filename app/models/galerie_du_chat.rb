# Les images partagées dans un chat — un salon de projet (`Campfire`) ou un
# message direct (`PingConversation`) —, pour la galerie de la visionneuse
# (Michael, 2026-10-13) : cliquer une image l'ouvre en grand, avec sous elle
# les vignettes de toutes les autres images de la conversation.
#
# Le fil n'affiche que ses 100 dernières lignes ; la galerie, elle, remonte
# plus loin — c'est justement ce qu'on attend d'elle : retrouver la photo de
# la semaine dernière sans faire défiler. Les réponses de fil comptent aussi :
# elles ont été partagées dans ce chat.
#
# Ordre de lecture (la plus ancienne d'abord), bornée aux LIMITE plus récentes.
class GalerieDuChat
  LIMITE = 200

  def self.pour(chat, limite: LIMITE)
    portee =
      case chat
      when Campfire
        ActiveStorage::Attachment.where(record_type: "CampfireLine", name: "attachment", record_id: chat.lines.select(:id))
      when PingConversation
        ActiveStorage::Attachment.where(record_type: "PingMessage", name: "files", record_id: chat.ping_messages.select(:id))
      else
        return []
      end

    portee.joins(:blob)
          .where("active_storage_blobs.content_type LIKE ?", "image/%")
          .includes(:blob)
          .order(created_at: :desc, id: :desc)
          .limit(limite)
          .to_a
          .reverse
  end
end
