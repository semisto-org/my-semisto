# v2 : « Mes échanges » et la page d'un échange de la marketplace
# (`/api/v1/my/marketplace/exchanges`), comme les vues v1 de
# `MySemisto::MarketplaceOrdersController` : la liste en deux (ce qu'on me
# demande, ce que j'ai demandé), puis un échange avec ce qui se passe
# maintenant et les gestes ouverts à celui qui regarde.
#
# Les textes sont ceux de la v1 (`marketplace.orders.*`, `MarketplaceHelper`).
# Ne voit un échange que son acheteur ou son vendeur (`involving`).
class MarketplaceOrderPage
  attr_reader :member

  def initialize(member)
    @member = member
  end

  def orders = MarketplaceOrder.involving(member).includes(:buyer, :seller, :listing).newest_first

  def find(id) = MarketplaceOrder.involving(member).find_by(id: id)

  def index_json
    all = orders.to_a
    {
      incoming: all.select { _1.seller?(member) }.map { row_json(_1) },
      outgoing: all.select { _1.buyer?(member) }.map { row_json(_1) }
    }
  end

  def row_json(order)
    seller = order.seller?(member)
    other = seller ? order.buyer : order.seller
    {
      id: order.id,
      role: seller ? "seller" : "buyer",
      listing: { id: order.marketplace_listing_id, title: order.listing.title },
      quantity: (order.quantity unless order.rental_period?),
      period: order.period_label&.upcase_first,
      other: { id: other.id, name: other.display_name },
      price: helpers.marketplace_order_price(order),
      status: order.status,
      status_label: I18n.t("marketplace.orders.statuses.#{order.status}"),
      created_on: I18n.l(order.created_at.to_date, format: "%-d %B %Y")
    }
  end

  # `paid` : retour de Stripe (`?paid=1`) sur un don pas encore confirmé.
  def show_json(order, paid: false)
    seller = order.seller?(member)
    buyer_first = helpers.marketplace_first_name(order.buyer)
    seller_first = helpers.marketplace_first_name(order.seller)
    amount = Semos.amount(order.amount_cents)
    row_json(order).merge(
      heading: I18n.t(seller ? "marketplace.orders.show.from" : "marketplace.orders.show.to", name: (seller ? order.buyer : order.seller).display_name),
      next_step: helpers.marketplace_order_next_step(order, seller),
      payment_pending: (I18n.t("marketplace.orders.show.payment_pending") if paid && order.donation? && order.accepted?),
      payment_kind: order.payment_kind,
      message: (order.message && { label: I18n.t("marketplace.orders.show.message", name: order.buyer.display_name), text: order.message }),
      seller_note: (order.seller_note && { label: I18n.t("marketplace.orders.show.message", name: order.seller.display_name), text: order.seller_note }),
      gestures: {
        answer: (seller && order.requested? ? { note_label: I18n.t("marketplace.orders.show.note", name: buyer_first) } : nil),
        receive: (if !seller && order.accepted? && order.semos?
                    { label: I18n.t("marketplace.orders.show.receive_semos", amount: amount, name: seller_first),
                      confirm: I18n.t("marketplace.orders.show.receive_confirm", amount: amount, name: order.seller.display_name) }
                  end),
        pay: (if !seller && order.accepted? && order.donation?
                { hint: I18n.t("marketplace.orders.show.receive_donation_hint", amount: euros(order.amount_cents)) }
              end),
        cancel: order.open?
      }
    )
  end

  private

  def helpers = ApplicationController.helpers
  def euros(cents) = helpers.number_to_currency(cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u")
end
