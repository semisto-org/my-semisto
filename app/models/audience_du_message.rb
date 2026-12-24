# frozen_string_literal: true

# À qui s'adresse un message de la section « Discussions » du collectif : tous les
# membres actifs (aucun groupe), ou les membres d'un ou plusieurs groupes du
# hub (`MessageGroupGrant`). L'auteur le lit toujours.
#
# Changer l'audience d'un message publié :
#   · qui la perd ne suit plus le message et ses notifications sur lui partent
#     (le lien ouvrirait une page fermée) ;
#   · qui la gagne est rendu à l'appelant, qui le prévient une fois.
class AudienceDuMessage
  class GroupeInconnu < StandardError; end

  # Les groupes demandés, tous du hub, ou `GroupeInconnu`.
  def self.groupes(hub, group_ids)
    ids = Array(group_ids).compact_blank.map(&:to_i).uniq
    return [] if ids.empty?

    groupes = Group.where(hub_id: hub.id, id: ids).to_a
    raise GroupeInconnu if groupes.size != ids.size

    groupes
  end

  # Les personnes que ces groupes touchent (membres actifs), auteur compris.
  def self.destinataires(hub, groupes, auteur:)
    actifs = Bibliotheque.membres_actifs(hub)
    return actifs if groupes.empty?

    actifs.where(id: GroupMembership.where(group_id: groupes.map(&:id)).select(:user_id))
          .or(actifs.where(id: auteur&.id))
  end

  # Pose l'audience. Renvoie les personnes qui viennent de la gagner.
  def self.appliquer!(recording, groupes)
    avant = Bibliotheque.audience_du_message(recording).pluck(:id)
    ids = groupes.map(&:id)
    MessageGroupGrant.where(recording_id: recording.id).where.not(group_id: ids).delete_all
    ids.each { |gid| MessageGroupGrant.find_or_create_by!(recording_id: recording.id, group_id: gid) }
    apres = Bibliotheque.audience_du_message(recording).pluck(:id)

    perdus = avant - apres
    if perdus.any?
      sous_le_message = Recording.where(id: recording.id).or(Recording.where(parent_id: recording.id)).select(:id)
      Subscription.where(subscribable_type: "Recording", subscribable_id: sous_le_message, user_id: perdus).delete_all
      Notification.where(recording_id: sous_le_message, recipient_id: perdus).delete_all
    end
    User.where(id: apres - avant).to_a
  end

  def self.json(recording)
    MessageGroupGrant.where(recording_id: recording.id).includes(:group).map { |g| { id: g.group_id, name: g.group.name } }
                     .sort_by { |g| g[:name].to_s.downcase }
  end
end
