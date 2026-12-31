# 2026-12-09, v2 : « Bons-cadeaux » de l'Academy (`GET /api/v1/my/academy/gift-vouchers`).
# Les types de bon (ce qu'on vend, réglable), les bons vendus (leur état, à qui
# ils sont partis, les places utilisées), quelques totaux et le lien public
# d'achat à partager.
class AcademyGiftVouchersResource
  include Alba::Resource

  Page = Data.define(:hub, :kinds, :vouchers, :orders)
  URLS = Rails.application.routes.url_helpers

  root_key :academy_gift_vouchers

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets(:settings) }
  attribute(:public_link) do |p|
    URLS.public_gift_vouchers_url(p.hub.slug, **ActionMailer::Base.default_url_options) if p.hub.slug.present?
  end
  attribute(:activity_types) { |p| p.hub.training_types.order(:name).map { |t| { id: t.id, nom: t.name } } }
  attribute(:vat_rate) { |p| p.hub.vat_rate_options }
  attribute(:types) { |p| p.kinds.map { |k| self.class.kind(k) } }
  attribute(:totaux) do |p|
    sold = p.vouchers.reject { |v| v.pending? || v.cancelled? }
    {
      sold: sold.size,
      amount_cents: sold.sum(&:amount_cents),
      places: sold.sum(&:places),
      used_seats: sold.sum(&:uses_count)
    }
  end
  attribute(:bons) { |p| p.vouchers.map { |v| self.class.voucher(v) } }
  # 2026-12-15 : l'offre entreprises : sa page publique, le palier de remise et
  # les commandes.
  attribute(:companies_link) do |p|
    URLS.public_gift_voucher_business_url(p.hub.slug, **ActionMailer::Base.default_url_options) if p.hub.slug.present?
  end
  attribute(:discount) { |p| self.class.discount(p.hub) }
  attribute(:commandes) { |p| p.orders.map { |o| self.class.order(o) } }

  def self.discount(hub)
    { seuil: hub.gift_voucher_discount_threshold, pourcentage: hub.gift_voucher_discount_percent.to_i }
  end

  def self.order(o)
    invoice = o.sales_invoice
    {
      id: o.id, company: o.company_name, vat_number: o.vat_number.presence, contact: o.contact_name, contact_email: o.contact_email,
      bons: o.gift_vouchers.size, amount_cents: o.total_cents, discount_percent: o.discount_percent,
      etat: o.status, state_label: I18n.t("gift_vouchers.business.states.#{o.status}"),
      facture: invoice && { id: invoice.id, numero: invoice.reference, sent: invoice.sent? },
      invoice_error: o.invoice_error.presence, ordered_on: o.created_at.iso8601, paid_on: o.paid_at&.iso8601,
      tracked_link: URLS.public_gift_voucher_order_url(o.access_token, **ActionMailer::Base.default_url_options),
      logo: (URLS.rails_blob_url(o.logo, **ActionMailer::Base.default_url_options) if o.logo.attached?),
      lignes: o.items.map { |i| { type: i.kind.name, places: i.places, quantite: i.quantity, price_cents: i.unit_cents } }
    }
  end

  def self.kind(k)
    {
      id: k.id, nom: k.name, description: k.description, activity_type_id: k.training_type_id,
      activity_type: k.training_type&.name, price_cents: k.price_cents, duo_price_cents: k.duo_price_cents, vat_rate: k.vat_rate,
      duo: k.duo, actif: k.active, position: k.position
    }
  end

  def self.voucher(v)
    state = v.state
    {
      id: v.id, code: v.code, type: v.kind.name, places: v.places, used_seats: v.uses_count,
      amount_cents: v.amount_cents, etat: state.to_s, state_label: I18n.t("gift_vouchers.states.#{state}"),
      purchaser: v.buyer_name, buyer_email: v.buyer_email,
      beneficiary: v.recipient_name, beneficiary_email: v.recipient_email,
      envoi: v.delivery, sending_on: v.deliver_at&.iso8601, delivered_on: v.delivered_at&.iso8601,
      expires_on: v.expires_on&.iso8601, bought_on: v.created_at.iso8601, order_id: v.gift_voucher_order_id
    }
  end
end
