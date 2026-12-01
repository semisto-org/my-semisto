# 2026-10-29 — le message qui accompagne une facture envoyée par e-mail, par
# structure et, au besoin, par pôle (Michael : « un email à un client du Design
# Labs n'est pas identique à un email à un participant Academy »).
class CreateInvoiceEmailTemplates < ActiveRecord::Migration[8.1]
  def change
    create_table :invoice_email_templates do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :structure, null: false, foreign_key: true
      t.references :pole, foreign_key: true
      t.string :subject, null: false
      t.timestamps
    end
    add_index :invoice_email_templates, %i[structure_id pole_id], unique: true, where: "pole_id IS NOT NULL",
              name: "index_invoice_email_templates_on_structure_and_pole"
    add_index :invoice_email_templates, :structure_id, unique: true, where: "pole_id IS NULL",
              name: "index_invoice_email_templates_on_structure_default"
  end
end
