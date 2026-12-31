module Legacy
  module Administratio
    # Étape 8 — `bank_connections` → `CashAccount` (référentiel hub-scopé).
    #
    # Colonnes legacy consommées :
    #   bank_connections.bank_name → CashAccount.name
    #   bank_connections.iban      → CashAccount.iban (verbatim, espaces compris)
    #   bank_connections.provider  → CashAccount.kind : "cash" → caisse, tout le
    #                                reste (coda_import, stripe) → compte "bank"
    #
    # FUSION (unicité caisse par hub) : chaque organisation legacy avait sa
    # connexion virtuelle « Caisse » (provider cash) — elles rejoignent LA caisse
    # du hub (les deux LegacyRefs pointent le même CashAccount). Un compte
    # bancaire rejoint un compte existant au même IBAN (créé à la main avant
    # import) — sinon création.
    #
    # PERDU (documenté, cible sans intégrations bancaires — choix du modèle) :
    # provider, provider_requisition_id, provider_account_id, institution_id
    # (IDs externes M4 : tous NULL au snapshot 2026-07-06 — rien à préserver),
    # status, consent_expires_at, last_synced_at, connected_by_id,
    # accounting_scope (« nursery » sur le compte VDK), is_virtual.
    class CashAccountImporter < BaseImporter
      def legacy_table = "bank_connections"
      def target_class = CashAccount

      private

      def attributes(row)
        {
          name: row[:bank_name].presence,
          iban: row[:iban].presence
        }.compact
      end

      def create_only_attributes(row) = { hub: hub, kind: kind(row) }

      def match_existing(row)
        if kind(row) == "cash"
          hub.cash_accounts.cash_registers.first
        elsif row[:iban].present?
          hub.cash_accounts.find_by(kind: "bank", iban: row[:iban])
        end
      end

      def kind(row) = row[:provider].to_s == "cash" ? "cash" : "bank"
    end
  end
end
