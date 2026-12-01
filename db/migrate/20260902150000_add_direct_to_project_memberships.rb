# #1021 (ISC-860) — D'OÙ VIENT CETTE APPARTENANCE ?
#
# Une `ProjectMembership` anonyme ne peut pas porter une liaison de groupe
# vivante. Sans provenance, sortir quelqu'un d'un groupe éjecterait une personne
# INVITÉE EN PROPRE d'un projet où elle avait sa place à elle — et la
# réconciliation ramènerait sans cesse celle qu'on vient de retirer à la main.
#
# D'où ce booléen, et son défaut : `true`. Tout ce qui existe aujourd'hui a été
# voulu personne par personne (invitation, ajout par un admin, API, import) —
# le backfill est donc le défaut lui-même, appliqué aux lignes existantes par
# PostgreSQL. Seule la matérialisation d'un groupe lié écrit `false`.
class AddDirectToProjectMemberships < ActiveRecord::Migration[8.1]
  def change
    add_column :project_memberships, :direct, :boolean, null: false, default: true
  end
end
