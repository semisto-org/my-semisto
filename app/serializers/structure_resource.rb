# Sérialisation API d'une structure juridique (les ids servent aux créations de
# pièces par l'API).
class StructureResource
  include Alba::Resource
  root_key :structure, :structures
  attributes :id, :name, :enterprise_number, :vat_regime, :default, :position,
             # Parité 2026-10-05 — l'identité commerciale (vague devis), désormais
             # écrite par l'API, se relit avec elle.
             :address, :email, :phone, :iban, :website, :terms_url,
             # Gouvernance (priorité 4) — dernière confirmation du registre UBO.
             :ubo_confirmed_on,
             # 2026-10-27 — factures de vente : prochain numéro, entreprise Recommand.
             :next_invoice_number, :recommand_company_id
  attribute(:ubo_status) { |structure| structure.ubo_status.to_s }
end
