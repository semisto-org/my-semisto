module Legacy
  module Academy
    # Run réel 2026-07-06 — volet FINANCES des inscriptions Academy, exclu par
    # design de la chaîne structurelle 6b.2 et rattrapé ici (plan §3bis / gap
    # RECONCILIATION « academy-finances ») :
    #
    #   • academy_registration_items (1 ligne par inscription au snapshot) →
    #     Participant.participant_category (posée seulement si vide) ;
    #   • amount_paid / payment_status → Payment réel du participant :
    #     `paid` → kind "full", `partial` → kind "deposit" (le solde reste visible
    #     via expected_cents vs paid_cents — le legacy ne stocke pas d'échéancier) ;
    #   • stripe_payment_intent_id → PRÉSERVÉ sur le Payment (M4 — le lien vers
    #     l'objet Stripe survit) ; paid_at ≈ updated_at legacy (meilleure
    #     approximation disponible, documenté au rapport de réconciliation) ;
    #   • enrichissements Participant depuis la ligne registration (les colonnes
    #     existent côté cible mais étaient hors périmètre 6b.2) : carpooling,
    #     departure_*, photo_consent, internal_note — remplis uniquement si vides
    #     (dans la DB de build ils sortent des défauts de création, jamais d'une
    #     saisie utilisateur).
    #
    # PROVENANCE : LegacyRef sous la clé NAMESPACÉE "academy_training_registrations#finances"
    # — la clé nue est déjà prise par l'import structurel (→ Participant). Le
    # Payment créé est le new_record de cette ref → rejeu idempotent strict.
    # Divergence documentée : le tarif legacy (unit_price − discount) n'a PAS de
    # champ cible par participant ; le prix de référence redevient celui de la
    # catégorie. Les montants PAYÉS, eux, sont exacts au centime.
    class RegistrationFinancesImporter < Importer
      def legacy_table = "academy_training_registrations#finances"
      def target_class = Payment

      private

      def attributes(row)
        { amount_cents: amount_paid_cents(row) }.compact
      end

      # Un Payment n'existe que s'il y a de l'argent payé ; la catégorie et les
      # enrichissements Participant s'appliquent dans tous les cas (idempotents,
      # only-if-blank) AVANT le go/no-go du Payment — une inscription sans
      # paiement reste correctement catégorisée.
      def build_record(attrs, row)
        participant = resolve!(row, fk_column: "registration_id",
                               legacy_table: "academy_training_registrations", legacy_id: row[:id])
        return nil unless participant

        apply_category(participant, row)
        enrich_participant(participant, row)
        return nil unless amount_paid_cents(row).positive?

        Payment.new(
          participant: participant,
          amount_cents: attrs[:amount_cents],
          status: "paid",
          kind: row[:payment_status].to_s == "partial" ? "deposit" : "full",
          stripe_payment_intent_id: row[:stripe_payment_intent_id].presence,
          paid_at: row[:updated_at]
        )
      end

      def apply_category(participant, row)
        return if participant.participant_category_id.present?
        return if row[:participant_category_id].blank?
        category = resolve!(row, fk_column: "participant_category_id",
                            legacy_table: "academy_participant_categories",
                            legacy_id: row[:participant_category_id])
        participant.update!(participant_category: category) if category
      end

      def enrich_participant(participant, row)
        fill = {}
        # « none » = covoiturage non renseigné (défaut NOT NULL depuis ISC-272) → à enrichir.
        carpool_unset = participant.carpooling.blank? || participant.carpooling == "none"
        fill[:carpooling] = row[:carpooling] if carpool_unset && row[:carpooling].present?
        fill[:departure_city] = row[:departure_city] if participant.departure_city.blank? && row[:departure_city].present?
        fill[:departure_country] = row[:departure_country] if participant.departure_country.blank? && row[:departure_country].present?
        fill[:departure_postal_code] = row[:departure_postal_code] if participant.departure_postal_code.blank? && row[:departure_postal_code].present?
        fill[:internal_note] = Legacy::Importer.rich_body(row[:internal_note]) if participant.internal_note.blank? && row[:internal_note].present?
        fill[:photo_consent] = true if row[:photo_consent] && !participant.photo_consent
        participant.update!(fill) if fill.any?
      end

      def amount_paid_cents(row)
        (row[:amount_paid].to_f * 100).round
      end
    end
  end
end
