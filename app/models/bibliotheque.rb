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
    return false if user.nil? || hub.nil? || hub.product?
    return false unless hub.memberships.exists?(user_id: user.id)
    return false if user.member_id.nil?

    enrollment = MemberEnrollment.find_by(member_id: user.member_id, hub_id: hub.id)
    return false if enrollment.nil?

    enrollment.left_on.nil? || enrollment.left_on > Date.current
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

    dossier = vault_recording
    while dossier&.recordable_type == "Vault"
      grants = VaultGroupGrant.where(recording_id: dossier.id).pluck(:group_id)
      if grants.any?
        group_ids = GroupMembership.where(user_id: user.id, group_id: grants).limit(1)
        return false unless group_ids.exists?
      end
      parent = dossier.parent
      break if parent.nil?
      dossier = parent
    end
    true
  end

  # Un élément (fichier, document, lien, sous-dossier) : on regarde son dossier
  # parent, ou lui-même s'il est la racine.
  def peut_voir?(user, recording)
    return false if recording.nil?
    return false unless recording.bucket.is_a?(Library)

    dossier = recording.recordable_type == "Vault" ? recording : recording.parent
    return false if dossier.nil?

    peut_voir_dossier?(user, dossier)
  end

  def peut_ecrire?(user, recording)
    peut_voir?(user, recording) # même porte : membre actif du dossier
  end

  # Library ids visible to `user` in `hub`, as a Relation (subquery-friendly).
  # Used by Recording.visible_to / openable_by so membership checks stay IN SQL
  # (ISC-884 counts queries on timesheet aggregates — no Ruby EXISTS round-trips).
  def libraries_visibles(user, hub)
    return Library.none if user.nil? || user.member_id.nil? || hub.nil? || hub.product?

    Library.where(hub_id: hub.id)
           .where(Membership.where(hub_id: hub.id, user_id: user.id).arel.exists)
           .where(
             MemberEnrollment.where(hub_id: hub.id, member_id: user.member_id)
                             .where("left_on IS NULL OR left_on > ?", Date.current)
                             .arel.exists
           )
  end
end
