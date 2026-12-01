# 2026-10-28 — la marketplace des membres : l'auteur d'une annonce retirée par
# la modération apprend pourquoi, et comment la remettre en ligne.
# 2026-10-29 — chaque étape d'un échange prévient l'autre partie : la demande et
# la réception au vendeur, l'accord et le refus à l'acheteur, l'annulation à
# celui qui ne l'a pas faite.
class MarketplaceMailer < ApplicationMailer
  def withdrawn(listing)
    @listing = listing
    @url = MySemisto::Routing.marketplace_url("/#{listing.id}")
    return if listing.member&.email.blank?

    mail(to: listing.member.email, subject: t("marketplace.mailer.withdrawn.subject", title: listing.title))
  end

  EVENTS = %w[requested accepted refused cancelled received].freeze

  def order_event(order, event)
    @order = order
    @event = event
    @listing = order.listing
    @recipient = recipient_for(order, event)
    @other = @recipient == order.seller ? order.buyer : order.seller
    @url = MySemisto::Routing.marketplace_url("/orders/#{order.id}")
    return if @recipient&.email.blank?

    mail(to: @recipient.email, subject: t("marketplace.mailer.order.#{event}.subject", title: @listing.title, name: @other.display_name))
  end

  private

  def recipient_for(order, event)
    case event
    when "requested", "received" then order.seller
    when "accepted", "refused" then order.buyer
    when "cancelled" then order.cancelled_by == order.buyer ? order.seller : order.buyer
    end
  end
end
