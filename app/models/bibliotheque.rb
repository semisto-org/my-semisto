# frozen_string_literal: true

# Accès à la Bibliothèque d'un collectif.
#
# Porte d'entrée : compte du hub + adhésion encore ouverte (`left_on` vide ou
# futur). Cotisation à jour non exigée. Hub produit : pas de bibliothèque.
#
# Dossiers : ouverts à tous les membres actifs, sauf `VaultGroupGrant` — alors
# seuls les groupes listés passent, et chaque ancêtre restreint aussi.
module Bibliotheque
  class AccesRefuse < StandardError
    attr_reader :library

    def initialize(library = nil)
      @library = library
      super(I18n.t("errors.bibliotheque.acces_refuse", default: "Cette bibliothèque n'est pas accessible."))
    end
  end

  module_function

  def membre_actif?(user, hub)
    return false if user.nil? || hub.nil?
    return false unless hub.memberships.exists?(user_id: user.id)
    return false if user.member_id.nil?

    enrollment = MemberEnrollment.find_by(member_id: user.member_id, hub_id: hub.id)
    return false if enrollment.nil?

    enrollment.left_on.nil? || enrollment.left_on > Date.current
  end

  # Les personnes actives du hub : un compte du hub (humain) et une adhésion
  # encore ouverte, la même porte que `membre_actif?`, en une requête.
  def membres_actifs(hub)
    return User.none if hub.nil?

    hub.users.where(kind: "human").where(
      MemberEnrollment.where(hub_id: hub.id)
                      .where("member_enrollments.member_id = users.member_id")
                      .where("left_on IS NULL OR left_on > ?", Date.current)
                      .arel.exists
    )
  end

  def writable?(user, library)
    library.is_a?(Library) && membre_actif?(user, library.hub)
  end

  # Le dossier (ou la racine) et TOUS ses ancêtres Vault doivent laisser passer.
  def peut_voir_dossier?(user, vault_recording)
    return false unless vault_recording&.recordable_type == "Vault"
    library = vault_recording.bucket
    return false unless library.is_a?(Library)
    return false unless membre_actif?(user, library.hub)

    folder = vault_recording
    while folder&.recordable_type == "Vault"
      grants = VaultGroupGrant.where(recording_id: folder.id).pluck(:group_id)
      if grants.any?
        group_ids = GroupMembership.where(user_id: user.id, group_id: grants).limit(1)
        return false unless group_ids.exists?
      end
      parent = folder.parent
      break if parent.nil?
      folder = parent
    end
    true
  end

  # Un élément (fichier, document, lien, sous-dossier) : on regarde son dossier
  # parent, ou lui-même s'il est la racine.
  def peut_voir?(user, recording)
    return false if recording.nil?
    return false unless recording.bucket.is_a?(Library)
    # Hors des dossiers (Tâches et Discussions du collectif) : tout membre actif,
    # sauf un message restreint à des groupes (et ce qui vit sous lui).
    unless dans_les_dossiers?(recording)
      return membre_actif?(user, recording.bucket.hub) && message_ouvert?(user, recording)
    end

    folder = recording.recordable_type == "Vault" ? recording : recording.parent
    return false if folder.nil?

    peut_voir_dossier?(user, folder)
  end

  # Le recording vit-il sous la racine des dossiers (et non sous le todoset ni
  # sous le tableau de messages) ?
  def dans_les_dossiers?(recording)
    node = recording
    while node
      return true if node.recordable_type == "Vault"
      return false if %w[Todoset MessageBoard].include?(node.recordable_type)

      node = node.parent
    end
    false
  end

  # ── Discussions du collectif restreints à des groupes (`MessageGroupGrant`) ──
  #
  # Un message sans restriction : tout membre actif. Restreint : les membres de
  # l'un de ses groupes, et toujours son auteur. Ses commentaires (et ce qui
  # vit sous eux) suivent le message.

  # Le message du collectif qui porte ce recording (lui-même, ou son ancêtre).
  def message_porteur(recording)
    node = recording
    while node
      return node if node.recordable_type == "Message" && node.bucket_type == "Library"

      node = node.parent
    end
    nil
  end

  def message_ouvert?(user, recording)
    message = message_porteur(recording)
    return true if message.nil?

    groups = MessageGroupGrant.where(recording_id: message.id).pluck(:group_id)
    return true if groups.empty?
    return false if user.nil?
    return true if message.creator_id == user.id

    GroupMembership.exists?(user_id: user.id, group_id: groups)
  end

  # Les ids des messages du collectif qu'un utilisateur ne peut PAS lire, en
  # sous-requête : restreints, sans qu'il soit dans l'un de leurs groupes ni
  # leur auteur. Sert aux scopes de lecture de la spine, pour que la recherche,
  # « Tout », les références et les listes ne laissent rien passer.
  def messages_fermes(user)
    restricted = MessageGroupGrant.select(:recording_id)
    return restricted if user.nil?

    open = MessageGroupGrant.where(group_id: GroupMembership.where(user_id: user.id).select(:group_id)).select(:recording_id)
    my_messages = Recording.where(creator_id: user.id, bucket_type: "Library", recordable_type: "Message").select(:id)
    MessageGroupGrant.where.not(recording_id: open).where.not(recording_id: my_messages).select(:recording_id)
  end

  # Retire d'un scope de recordings de Bibliothèque les messages fermés à cette
  # personne, leurs commentaires et ce qui vit sous ces commentaires. En SQL.
  def sans_messages_fermes(scope, user)
    closed = messages_fermes(user)
    closed_below = Recording.unscoped.where(parent_id: closed).select(:id)
    scope.where.not(id: closed)
         .where("recordings.parent_id IS NULL OR recordings.parent_id NOT IN (#{closed.to_sql}) " \
                "AND recordings.parent_id NOT IN (#{closed_below.to_sql})")
  end

  # Qui lit un message du collectif : les membres actifs, bornés à ses groupes
  # quand il est restreint (l'auteur reste dans l'audience).
  def audience_du_message(message_recording)
    hub = message_recording.bucket.hub
    active = membres_actifs(hub)
    groups = MessageGroupGrant.where(recording_id: message_recording.id).select(:group_id)
    return active unless MessageGroupGrant.exists?(recording_id: message_recording.id)

    active.where(id: GroupMembership.where(group_id: groups).select(:user_id))
          .or(active.where(id: message_recording.creator_id))
  end

  def peut_ecrire?(user, recording)
    peut_voir?(user, recording) # même porte : membre actif du dossier
  end

  # Library ids visible to `user` in `hub`, as a Relation (subquery-friendly).
  # Used by Recording.visible_to / openable_by so membership checks stay IN SQL
  # (ISC-884 counts queries on timesheet aggregates — no Ruby EXISTS round-trips).
  def libraries_visibles(user, hub)
    return Library.none if user.nil? || user.member_id.nil? || hub.nil?

    Library.where(hub_id: hub.id)
           .where(Membership.where(hub_id: hub.id, user_id: user.id).arel.exists)
           .where(
             MemberEnrollment.where(hub_id: hub.id, member_id: user.member_id)
                             .where("left_on IS NULL OR left_on > ?", Date.current)
                             .arel.exists
           )
  end
end
