module Legacy
  module Nurserio
    # P.1 — `nursery_orders` → Nursery::Order (hub-scopé). Le legacy était ANONYME
    # (customer_id texte libre) : on résout le Member par EMAIL si possible (§2.1), sinon
    # member_id reste nil et le snapshot nom/email/tél est conservé. Statuts + timestamps
    # (prepared_at/ready_at/picked_up_at) PRÉSERVÉS ; numéros PEP-{année}-{NNNN} repris
    # TELS QUELS (fournis en attributs → jamais regénérés).
    #
    # La machine d'états gardée ne bloque PAS l'import : la validation de transition ne
    # s'applique qu'aux mises à jour (`persisted? && status_changed?`), jamais à la
    # création — un ordre legacy « ready » ou « picked_up » se crée directement.
    class OrderImporter < BaseImporter
      # legacy « picked-up » → `picked_up` (le reste verbatim si valide).
      STATUS_MAP = { "picked-up" => "picked_up" }.freeze
      PRICE_LEVELS = Nursery::Order::PRICE_LEVELS

      def legacy_table = "nursery_orders"
      def target_class = Nursery::Order

      private

      def attributes(row)
        member = resolve_member(row)
        {
          member: member,
          customer_name: row[:customer_name].to_s,
          customer_email: customer_email(row),
          customer_phone: row[:customer_phone].to_s,
          is_member: member.present? || !!row[:is_member],
          price_level: PRICE_LEVELS.include?(row[:price_level].to_s) ? row[:price_level] : "standard",
          status: map_status(row[:status]),
          order_number: row[:order_number].presence, # PEP legacy préservé
          pickup_site: resolve_site(row, "pickup_nursery_id", row[:pickup_nursery_id]),
          subtotal_cents: cents(row[:subtotal]).to_i,
          total_cents: cents(row[:total]).to_i,
          subtotal_semos: row[:subtotal_semos].to_i,
          total_semos: row[:total_semos].to_i,
          notes: row[:notes].to_s,
          prepared_at: row[:prepared_at], ready_at: row[:ready_at], picked_up_at: row[:picked_up_at],
          desired_pickup_on: row[:desired_pickup_on]
        }
      end

      def create_only_attributes(_row) = { hub: hub }

      # Membre résolu par email (§2.1) ; absent/inconnu → nil + snapshot conservé.
      def resolve_member(row)
        email = customer_email(row)
        return nil if email.blank?
        Member.find_by(email: email.strip.downcase)
      end

      def customer_email(row) = row[:customer_email].to_s

      def map_status(value)
        mapped = STATUS_MAP.fetch(value.to_s, value.to_s)
        Nursery::Order::STATUSES.include?(mapped) ? mapped : "new"
      end
    end
  end
end
