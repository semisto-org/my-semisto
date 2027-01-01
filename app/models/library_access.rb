# frozen_string_literal: true

# Accès à la Bibliothèque d'un collectif.
#
# Porte d'entrée : compte du hub + adhésion encore ouverte (`left_on` vide ou
# futur). Cotisation à jour non exigée. Hub produit : pas de bibliothèque.
#
# Dossiers : ouverts à tous les membres actifs, sauf `VaultGroupGrant` — alors
# seuls les groupes listés passent, et chaque ancêtre restreint aussi.
module LibraryAccess
  class AccessDenied < StandardError
    attr_reader :library

    def initialize(library = nil)
      @library = library
      super(I18n.t("errors.bibliotheque.acces_refuse", default: "Cette bibliothèque n'est pas accessible."))
    end
  end

  module_function

  def active_member?(user, hub)
    return false if user.nil? || hub.nil?
    return false unless hub.memberships.exists?(user_id: user.id)
    return false if user.member_id.nil?

    enrollment = MemberEnrollment.find_by(member_id: user.member_id, hub_id: hub.id)
    return false if enrollment.nil?

    enrollment.left_on.nil? || enrollment.left_on > Date.current
  end

  # Les personnes actives du hub : un compte du hub (humain) et une adhésion
  # encore ouverte, la même porte que `active_member?`, en une requête.
  def active_members(hub)
    return User.none if hub.nil?

    hub.users.where(kind: "human").where(
      MemberEnrollment.where(hub_id: hub.id)
                      .where("member_enrollments.member_id = users.member_id")
                      .where("left_on IS NULL OR left_on > ?", Date.current)
                      .arel.exists
    )
  end

  def writable?(user, library)
    library.is_a?(Library) && active_member?(user, library.hub)
  end

  # Le dossier (ou la racine) et TOUS ses ancêtres Vault doivent laisser passer.
  def can_see_folder?(user, vault_recording)
    return false unless vault_recording&.recordable_type == "Vault"
    library = vault_recording.bucket
    return false unless library.is_a?(Library)
    return false unless active_member?(user, library.hub)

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
  def can_see?(user, recording)
    return false if recording.nil?
    return false unless recording.bucket.is_a?(Library)
    # Hors des dossiers (Tâches et Discussions du collectif) : tout membre actif,
    # sauf un message ou une liste restreints à des groupes (et ce qui vit dessous).
    unless in_folders?(recording)
      return active_member?(user, recording.bucket.hub) && open_carrier?(user, recording)
    end

    folder = recording.recordable_type == "Vault" ? recording : recording.parent
    return false if folder.nil?

    can_see_folder?(user, folder)
  end

  # Le recording vit-il sous la racine des dossiers (et non sous le todoset ni
  # sous le tableau de messages) ?
  def in_folders?(recording)
    node = recording
    while node
      return true if node.recordable_type == "Vault"
      return false if %w[Todoset MessageBoard].include?(node.recordable_type)

      node = node.parent
    end
    false
  end

  # ── Discussions et listes de tâches du collectif restreintes à des groupes ──
  #
  # Un message (`MessageGroupGrant`) ou une liste (`TodolistGroupGrant`) sans
  # restriction : tout membre actif. Restreint : les membres de l'un de ses
  # groupes, et toujours son auteur (pour une liste, la personne responsable
  # aussi). Tout ce qui vit dessous, à n'importe quelle profondeur, suit.

  CARRIER_GRANTS = { "Message" => "MessageGroupGrant", "Todolist" => "TodolistGroupGrant" }.freeze

  # Le message ou la liste du collectif qui porte ce recording (lui-même, ou son ancêtre).
  def carrier(recording)
    node = recording
    while node
      return node if CARRIER_GRANTS.key?(node.recordable_type) && node.bucket_type == "Library"

      node = node.parent
    end
    nil
  end

  def grants_of(carrier) = CARRIER_GRANTS.fetch(carrier.recordable_type).constantize.where(recording_id: carrier.id)

  # Ce recording vit-il sous un message ou une liste restreints ?
  def restricted_carrier(recording)
    found = carrier(recording)
    found if found && grants_of(found).exists?
  end

  def open_carrier?(user, recording)
    found = restricted_carrier(recording)
    return true if found.nil?
    return false if user.nil?
    return true if standing_readers(found).include?(user.id)

    GroupMembership.exists?(user_id: user.id, group_id: grants_of(found).select(:group_id))
  end

  # Qui garde l'accès quels que soient les groupes.
  def standing_readers(carrier)
    [ carrier.creator_id, (carrier.recordable.responsible_id if carrier.recordable_type == "Todolist") ].compact
  end

  # Les ids des messages et des listes du collectif qu'un utilisateur ne peut
  # PAS lire, en SQL : restreints, sans qu'il soit dans l'un de leurs groupes ni
  # leur auteur ni responsable. Sert aux scopes de lecture de la spine, pour que
  # la recherche, « Tout », les références et les listes ne laissent rien passer.
  def closed_carriers(user)
    CARRIER_GRANTS.values.map { |name| closed_by(name.constantize, user).to_sql }.join(" UNION ")
  end

  def closed_by(grants, user)
    restricted = grants.select(:recording_id)
    return restricted if user.nil?

    open = grants.where(group_id: GroupMembership.where(user_id: user.id).select(:group_id)).select(:recording_id)
    mine = Recording.unscoped.where(creator_id: user.id, bucket_type: "Library", recordable_type: CARRIER_GRANTS.keys).select(:id)
    led = Recording.unscoped.where(recordable_type: "Todolist", recordable_id: Todolist.where(responsible_id: user.id).select(:id)).select(:id)
    restricted.where.not(recording_id: open).where.not(recording_id: mine).where.not(recording_id: led)
  end

  # Retire d'un scope de recordings de Bibliothèque les messages et les listes
  # fermés à cette personne, et tout ce qui vit dessous. En SQL.
  def without_closed(scope, user)
    scope.where("recordings.id NOT IN (#{subtree_sql(closed_carriers(user))})")
  end

  # Ces racines et toute leur descendance.
  def subtree_sql(roots)
    "WITH RECURSIVE subtree(id) AS (SELECT roots.recording_id FROM (#{roots}) AS roots " \
      "UNION SELECT child.id FROM recordings child JOIN subtree ON child.parent_id = subtree.id) SELECT subtree.id FROM subtree"
  end

  def subtree_ids(root_id)
    Recording.connection.select_values(subtree_sql("SELECT #{root_id.to_i}::bigint AS recording_id"))
  end

  # Qui lit un message ou une liste du collectif : les membres actifs, bornés à
  # ses groupes quand il est restreint (auteur et responsable compris).
  def carrier_audience(carrier)
    active = active_members(carrier.bucket.hub)
    return active unless grants_of(carrier).exists?

    active.where(id: GroupMembership.where(group_id: grants_of(carrier).select(:group_id)).select(:user_id))
          .or(active.where(id: standing_readers(carrier)))
  end

  def can_write?(user, recording)
    can_see?(user, recording) # même porte : membre actif du dossier
  end

  # Library ids visible to `user` in `hub`, as a Relation (subquery-friendly).
  # Used by Recording.visible_to / openable_by so membership checks stay IN SQL
  # (ISC-884 counts queries on timesheet aggregates — no Ruby EXISTS round-trips).
  def visible_libraries(user, hub)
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
