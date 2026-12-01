# 2026-10-28 — la marketplace des membres : les libellés d'une annonce, écrits
# une fois pour la carte et pour la page.
module MarketplaceHelper
  # « 0,5 Semos le pot », « 3 Semos par journée », « 2 Semos ».
  def marketplace_semos_label(listing)
    return unless listing.price_semos_cents
    price = t("marketplace.price.semos", amount: Semos.amount(listing.price_semos_cents))
    marketplace_with_unit(listing, price)
  end

  # « 20 € de don à Semisto », avec l'unité si elle est seule à porter le prix.
  def marketplace_donation_label(listing)
    return unless listing.donation_cents
    price = t("marketplace.price.donation", amount: Semos.amount(listing.donation_cents))
    listing.price_semos_cents ? price : marketplace_with_unit(listing, price)
  end

  def marketplace_stock_label(listing)
    return t("marketplace.stock.unlimited") if listing.unlimited_stock?
    t("marketplace.stock.count", count: listing.stock)
  end

  def marketplace_location_label(listing)
    listing.online? ? t("marketplace.location.online") : t("marketplace.location.pickup", place: listing.location)
  end

  # Le total d'un échange : « 1,5 Semos » ou « 40 € de don à Semisto ».
  def marketplace_order_price(order)
    amount = Semos.amount(order.amount_cents)
    order.semos? ? t("marketplace.price.semos", amount: amount) : t("marketplace.price.donation", amount: amount)
  end

  # Ce qui se passe maintenant, dit à celui qui regarde (vendeur ou acheteur).
  def marketplace_order_next_step(order, seller)
    side = seller ? "seller" : "buyer"
    t("marketplace.orders.next.#{order.status}.#{side}#{"_#{order.payment_kind}" if order.accepted? && !seller}",
      name: marketplace_first_name(seller ? order.buyer : order.seller))
  end

  def marketplace_first_name(member) = member.name.to_s.split.first.presence || member.display_name

  private

  def marketplace_with_unit(listing, price)
    return t("marketplace.price.per_day", price: price) if listing.rental?
    listing.unit.present? ? t("marketplace.price.per_unit", price: price, unit: listing.unit) : price
  end
end
