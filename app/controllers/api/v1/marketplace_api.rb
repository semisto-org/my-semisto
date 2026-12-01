module Api
  module V1
    # 2026-10-29 — ce que les deux lectures de la marketplace partagent : le
    # membre derrière le jeton (la marketplace est entre membres ; un compte
    # sans fiche membre reçoit 403 not_a_member) et la forme JSON.
    module MarketplaceApi
      extend ActiveSupport::Concern

      included do
        before_action :set_marketplace_member
      end

      private

      def set_marketplace_member
        @member = Current.user.member
        render_error("not_a_member", :forbidden) unless @member
      end

      def listing_json(listing, detail: false)
        json = {
          id: listing.id, kind: listing.kind, title: listing.title, status: listing.status,
          price_semos_cents: listing.price_semos_cents, donation_cents: listing.donation_cents,
          unit: listing.rental? ? nil : listing.unit, per_day: listing.rental?, stock: listing.stock,
          location_kind: listing.location_kind, location: listing.location,
          validated: listing.validated?, validated_at: listing.validated_at, published_at: listing.published_at,
          author: member_json(listing.member), mine: listing.authored_by?(@member),
          url: MySemisto::Routing.marketplace_url("/#{listing.id}")
        }
        return json unless detail
        json.merge(
          description_html: listing.description&.body&.to_html.to_s,
          description_text: listing.description&.to_plain_text.to_s,
          photos_count: listing.photos.attachments.size,
          withdrawal_reason: (listing.withdrawal_reason if listing.authored_by?(@member)),
          booked_periods: listing.rental? ? booked_periods(listing) : nil
        )
      end

      # Les dates déjà tenues d'une location, à partir d'aujourd'hui.
      def booked_periods(listing)
        listing.orders.holding_dates.where(ends_on: Date.current..).order(:starts_on)
               .pluck(:starts_on, :ends_on).map { |from, to| { starts_on: from, ends_on: to } }
      end

      def order_json(order)
        { id: order.id, status: order.status, role: order.seller?(@member) ? "seller" : "buyer",
          listing: { id: order.marketplace_listing_id, title: order.listing.title, kind: order.listing.kind },
          buyer: member_json(order.buyer), seller: member_json(order.seller),
          quantity: order.quantity, starts_on: order.starts_on, ends_on: order.ends_on,
          payment_kind: order.payment_kind, amount_cents: order.amount_cents,
          message: order.message, seller_note: order.seller_note,
          created_at: order.created_at, accepted_at: order.accepted_at, refused_at: order.refused_at,
          received_at: order.received_at, cancelled_at: order.cancelled_at,
          semos_entry_id: order.semos_entry_id,
          url: MySemisto::Routing.marketplace_url("/orders/#{order.id}") }
      end

      def member_json(member) = { id: member.id, name: member.display_name }
    end
  end
end
