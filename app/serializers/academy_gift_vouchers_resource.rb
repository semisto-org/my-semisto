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
  attribute(:lien_public) do |p|
    URLS.public_gift_vouchers_url(p.hub.slug, **ActionMailer::Base.default_url_options) if p.hub.slug.present?
  end
  attribute(:types_activite) { |p| p.hub.training_types.order(:name).map { |t| { id: t.id, nom: t.name } } }
  attribute(:taux_tva) { |p| p.hub.vat_rate_options }
  attribute(:types) { |p| p.kinds.map { |k| self.class.kind(k) } }
  attribute(:totaux) do |p|
    vendus = p.vouchers.reject { |v| v.pending? || v.cancelled? }
    {
      vendus: vendus.size,
      montant_cents: vendus.sum(&:amount_cents),
      places: vendus.sum(&:places),
      places_utilisees: vendus.sum(&:uses_count)
    }
  end
  attribute(:bons) { |p| p.vouchers.map { |v| self.class.voucher(v) } }
  # 2026-12-15 : l'offre entreprises : sa page publique, le palier de remise et
  # les commandes.
  attribute(:lien_entreprises) do |p|
    URLS.public_gift_voucher_business_url(p.hub.slug, **ActionMailer::Base.default_url_options) if p.hub.slug.present?
  end
  attribute(:remise) { |p| self.class.discount(p.hub) }
  attribute(:commandes) { |p| p.orders.map { |o| self.class.order(o) } }

  def self.discount(hub)
    { seuil: hub.gift_voucher_discount_threshold, pourcentage: hub.gift_voucher_discount_percent.to_i }
  end

  def self.order(o)
    invoice = o.sales_invoice
    {
      id: o.id, entreprise: o.company_name, numero_tva: o.vat_number.presence, contact: o.contact_name, contact_email: o.contact_email,
      bons: o.gift_vouchers.size, montant_cents: o.total_cents, remise_pourcentage: o.discount_percent,
      etat: o.status, etat_libelle: I18n.t("gift_vouchers.business.states.#{o.status}"),
      facture: invoice && { id: invoice.id, numero: invoice.reference, envoyee: invoice.sent? },
      erreur_facture: o.invoice_error.presence, commandee_le: o.created_at.iso8601, payee_le: o.paid_at&.iso8601,
      lien_suivi: URLS.public_gift_voucher_order_url(o.access_token, **ActionMailer::Base.default_url_options),
      logo: (URLS.rails_blob_url(o.logo, **ActionMailer::Base.default_url_options) if o.logo.attached?),
      lignes: o.items.map { |i| { type: i.kind.name, places: i.places, quantite: i.quantity, prix_cents: i.unit_cents } }
    }
  end

  def self.kind(k)
    {
      id: k.id, nom: k.name, description: k.description, type_activite_id: k.training_type_id,
      type_activite: k.training_type&.name, prix_cents: k.price_cents, prix_duo_cents: k.duo_price_cents, taux_tva: k.vat_rate,
      duo: k.duo, actif: k.active, position: k.position
    }
  end

  def self.voucher(v)
    etat = v.state
    {
      id: v.id, code: v.code, type: v.kind.name, places: v.places, places_utilisees: v.uses_count,
      montant_cents: v.amount_cents, etat: etat.to_s, etat_libelle: I18n.t("gift_vouchers.states.#{etat}"),
      acheteur: v.buyer_name, acheteur_email: v.buyer_email,
      beneficiaire: v.recipient_name, beneficiaire_email: v.recipient_email,
      envoi: v.delivery, envoi_le: v.deliver_at&.iso8601, livre_le: v.delivered_at&.iso8601,
      expire_le: v.expires_on&.iso8601, achete_le: v.created_at.iso8601, commande_id: v.gift_voucher_order_id
    }
  end
end
