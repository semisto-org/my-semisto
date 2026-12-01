# Mandat Michael 2026-07-10 — remettre en place les ACCÈS My Semisto accordés à une
# activité de formation EN PLUS des participants (l'organisateur, le formateur…), tel
# que le legacy `academy_trainings.access_contact_ids`. L'activité EST le projet
# kind:academy (invariant ISA) → l'accès vit sur `projects`, MIROIR EXACT de
# `facilitator_ids` (jsonb, défaut [], not null — animateurs de l'activité, ajouté en
# 20260705130000). Ici on stocke des IDs de CONTACTS (pas d'Users) : un accédant est
# une personne du CRM ; le portail le résout LIVE vers son Member (par member_id/email)
# et lui ouvre la fiche « comme si on était participant » (lecture, PAS d'upload).
class AddAccessContactIdsToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :access_contact_ids, :jsonb, default: [], null: false
  end
end
