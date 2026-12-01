# #649 — un GROUPE de tâches : un conteneur NOMMÉ dans une liste (leur « Add a
# group », VISUAL-SPEC §20 ; `div.todolist__groups` dans leur DOM §18).
#
# Nu par construction : le titre vit sur le `Recording`, l'ordre sur sa
# `position`, l'archivage sur son statut. Tout ce qu'un groupe sait faire, il le
# tient de la spine — c'est précisément la raison du choix « entité » plutôt que
# « chaîne » (`Todo#group_name`) : un groupe est une chose qu'on nomme, qu'on
# range, qu'on archive et qu'on lit par l'API.
class TodoGroup < ApplicationRecord
  include Recordable

  # ── Parité interface ↔ API (2026-10-05) — les gestes de l'écran ──────────────

  # Au PIED des groupes de la liste — leur « Add a group » ajoute en bas. Une
  # position posée parmi des NULL trierait le nouveau EN TÊTE (NULLS LAST) : la
  # fratrie se numérote donc d'abord si elle ne l'est pas (`landing_position_for`).
  def self.add_to!(list, creator:, title:)
    groupe = Recording.compose!(bucket: list.bucket, creator: creator, parent: list,
                                recordable: new, title: title.to_s.squish,
                                position: list.landing_position_for("TodoGroup"))
    groupe.record_event!(actor: creator, action: "created")
    groupe
  end

  def rename!(title) = recording.update!(title: title.to_s.squish)

  # #738 — l'ordre COMPLET des groupes d'une liste, relu du DOM par le client.
  # `scope` est la portée de qui demande : un id qui n'est pas un groupe de
  # CETTE liste n'est pas trouvé (404) — la portée de la requête EST le refus.
  def self.reorder_in!(list, entries, scope:)
    groupes = scope.where(recordable_type: "TodoGroup", parent_id: list.id)
    Recording.transaction do
      Array(entries).each do |entry|
        entry = entry.to_h.with_indifferent_access
        groupes.find(entry[:id].to_i).update!(position: entry[:position].to_i)
      end
    end
  end
end
