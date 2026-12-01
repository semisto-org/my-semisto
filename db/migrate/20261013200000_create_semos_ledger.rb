# Semos — phase 2 de l'epic #826 (SEQUENCING 9.2, ISC-216→219) : le registre.
#
# Trois tables, hors spine (décision P18/D6 du plan Semos) :
#   - `semos_policies` : les règles de la monnaie d'un hub, à effet daté. Une
#     règle ne se corrige pas, elle se remplace (patron ContributionRule).
#   - `semos_accounts` : les comptes. Un portefeuille par membre (global,
#     domicilié dans le hub dont la règle s'applique), un par pôle, et trois
#     comptes système par hub — émission, pot commun, fonte (D6/D20/D21).
#   - `semos_entries` : le grand livre. Chaque écriture débite un compte et en
#     crédite un autre d'un montant strictement positif (ISC-216), ne se modifie
#     jamais (ISC-217), et porte l'empreinte de la précédente (chaînage, D5).
#
# Les montants sont en centi-Semos (entiers, convention `*_cents`) : 0,5 h
# bénévole = 50. Aucun solde n'est stocké (ISC-219).
class CreateSemosLedger < ActiveRecord::Migration[8.1]
  def change
    create_table :semos_policies do |t|
      t.references :hub, null: false, foreign_key: true
      t.date :effective_from, null: false
      # Les taux sont en points de base : 300 = 3 %.
      t.integer :demurrage_rate_bp, null: false
      t.integer :invoice_fee_rate_bp, null: false
      t.integer :supplies_fee_rate_bp, null: false
      t.integer :client_share_rate_bp, null: false
      t.integer :initial_credit_cents, null: false
      t.integer :member_floor_cents, null: false
      t.integer :reference_hourly_rate_cents, null: false
      t.integer :history_spread_months, null: false
      t.date :history_cutoff_on
      t.text :note
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :semos_policies, %i[hub_id effective_from], unique: true
    add_check_constraint :semos_policies, "member_floor_cents <= 0", name: "semos_policies_floor_not_positive"
    add_check_constraint :semos_policies,
      "demurrage_rate_bp BETWEEN 0 AND 10000 AND invoice_fee_rate_bp BETWEEN 0 AND 10000 " \
      "AND supplies_fee_rate_bp BETWEEN 0 AND 10000 AND client_share_rate_bp BETWEEN 0 AND 10000",
      name: "semos_policies_rates_in_range"

    create_table :semos_accounts do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :kind, null: false
      t.references :member, foreign_key: true
      t.references :pole, foreign_key: true
      t.string :status, null: false, default: "active"
      t.datetime :activated_at
      t.datetime :frozen_at
      t.datetime :closed_at
      t.timestamps
    end
    # Un seul portefeuille OUVERT par membre, tous hubs confondus (le portefeuille
    # est global). Un portefeuille clos par une fusion de doublons reste attaché au
    # survivant, avec son historique, sans compter comme second portefeuille.
    add_index :semos_accounts, :member_id, unique: true, where: "status <> 'closed'",
      name: "index_semos_accounts_one_open_wallet_per_member"
    add_index :semos_accounts, :pole_id, unique: true, where: "status <> 'closed'",
      name: "index_semos_accounts_one_open_wallet_per_pole"
    add_index :semos_accounts, %i[hub_id kind], unique: true,
      where: "kind IN ('emission', 'community_pot', 'burn')",
      name: "index_semos_accounts_one_system_account_per_kind"
    add_check_constraint :semos_accounts,
      "kind IN ('member', 'pole', 'emission', 'community_pot', 'burn')", name: "semos_accounts_kind_known"
    add_check_constraint :semos_accounts, "status IN ('active', 'frozen', 'closed')", name: "semos_accounts_status_known"
    add_check_constraint :semos_accounts,
      "(kind = 'member') = (member_id IS NOT NULL) AND (kind = 'pole') = (pole_id IS NOT NULL)",
      name: "semos_accounts_owner_matches_kind"

    create_table :semos_entries do |t|
      t.bigint :sequence, null: false
      t.references :debit_account, null: false, foreign_key: { to_table: :semos_accounts }
      t.references :credit_account, null: false, foreign_key: { to_table: :semos_accounts }
      t.bigint :amount_cents, null: false
      t.string :kind, null: false
      t.date :occurred_on, null: false
      t.text :memo
      t.string :source_type
      t.bigint :source_id
      t.string :source_label
      t.references :policy, foreign_key: { to_table: :semos_policies }
      t.jsonb :policy_snapshot, null: false, default: {}
      t.references :reversed_entry, foreign_key: { to_table: :semos_entries }, index: { unique: true }
      t.references :created_by, foreign_key: { to_table: :users }
      t.string :prev_hash, null: false
      t.string :entry_hash, null: false
      t.datetime :created_at, null: false
    end
    add_index :semos_entries, :sequence, unique: true
    add_index :semos_entries, :entry_hash, unique: true
    add_index :semos_entries, %i[source_type source_id]
    add_check_constraint :semos_entries, "amount_cents > 0", name: "semos_entries_amount_positive"
    add_check_constraint :semos_entries, "debit_account_id <> credit_account_id", name: "semos_entries_two_accounts"
  end
end
