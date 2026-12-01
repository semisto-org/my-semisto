# Gouvernance (audit comptable 2026-10-20, priorité 4). Ce que le Code des
# sociétés et des associations demande à une ASBL de tenir à côté de ses
# comptes :
#
#   • le REGISTRE DES MEMBRES (art. 9:3) : nom, prénom et DOMICILE de chaque
#     membre effectif, et les décisions d'admission, de démission et
#     d'exclusion, datées → `members.address`, `member_enrollments.leave_reason`
#     (la date de sortie existait déjà : `left_on`) ;
#   • le CONSEIL D'ADMINISTRATION : qui exerce quel mandat, depuis quand,
#     jusqu'à quand, nommé par quelle AG, publié au Moniteur belge quand →
#     `board_mandates` ;
#   • le REGISTRE UBO : sa confirmation annuelle → `structures.ubo_confirmed_on`.
class CreateBoardMandatesAndRegisters < ActiveRecord::Migration[8.1]
  def change
    add_column :members, :address, :text, null: false, default: ""
    add_column :member_enrollments, :leave_reason, :string
    add_check_constraint :member_enrollments,
      "leave_reason IS NULL OR leave_reason IN ('demission', 'reputee_demission', 'exclusion', 'deces')",
      name: "member_enrollments_leave_reason_known"
    add_column :structures, :ubo_confirmed_on, :date

    create_table :board_mandates do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.references :member, foreign_key: true
      t.string :full_name, null: false
      t.string :role, null: false, default: "administrateur"
      t.date :starts_on, null: false
      t.date :ends_on
      t.references :appointed_by_assembly, foreign_key: { to_table: :general_assemblies }
      t.date :published_on
      t.date :ended_on
      t.text :notes, null: false, default: ""
      t.timestamps
    end
    add_check_constraint :board_mandates,
      "role IN ('president', 'vice_president', 'tresorier', 'secretaire', 'administrateur', 'delegue_gestion_journaliere')",
      name: "board_mandates_role_known"
    add_check_constraint :board_mandates, "ends_on IS NULL OR ends_on >= starts_on", name: "board_mandates_ends_after_start"
    add_check_constraint :board_mandates, "ended_on IS NULL OR ended_on >= starts_on", name: "board_mandates_ended_after_start"
  end
end
