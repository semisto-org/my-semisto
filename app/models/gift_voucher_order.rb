# 2026-12-15 (Michael) : une COMMANDE ENTREPRISE de bons-cadeaux Academy.
#
#   ordered ──(facture émise)──▶ invoiced ──(facture payée)──▶ paid
#      └──────────────┴──────────▶ cancelled
#
# Une entreprise commande des bons en nombre sur une page publique
# (`/gift-vouchers/:hub/business`) : combien de bons de chaque type, une place
# ou duo, ses coordonnées de facturation, une illustration et un mot communs,
# son logo. Les bons naissent tout de suite, « en attente », rattachés à la
# commande. Michael a fixé le reste :
#
#   • la facture est émise AUTOMATIQUEMENT par My Semisto (facture de vente de
#     l'Administratif, prix TVAC, pôle Academy, catégorie « Bons-cadeaux ») et
#     part comme les autres (Peppol par Recommand, ou e-mail) : `invoice!`,
#     appelé par `GiftVoucherOrderInvoiceJob` juste après la commande ;
#   • les bons ne sont émis qu'une fois la facture PAYÉE, c'est-à-dire quand sa
#     recette passe « encaissée » (rapprochement d'un virement, ou geste manuel
#     dans l'Administratif) : `Revenue` appelle `fulfil!` ;
#   • tous partent à la PERSONNE DE CONTACT, qui les distribue : un seul e-mail,
#     un PDF de tous les bons (une page par bon) et le récapitulatif des codes ;
#   • un palier de remise sur quantité, réglé par hub (`Hub#gift_voucher_discount_for`),
#     figé sur la commande (`discount_percent`).
#
# Si l'émission échoue (exercice clôturé, client incomplet…), le brouillon de
# facture reste dans l'Administratif et `invoice_error` dit pourquoi : l'équipe
# le corrige et relance (« Émettre la facture », API `invoice`), ou l'émet à la
# main. Les bons partent de toute façon au paiement de CETTE facture.
class GiftVoucherOrder < ApplicationRecord
  STATUSES = %w[ordered invoiced paid cancelled].freeze
  MAX_VOUCHERS = 200
  LOGO_TYPES = %w[image/png image/jpeg].freeze
  LOGO_MAX_BYTES = 2.megabytes

  class Refused < StandardError; end

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :contact, optional: true
  belongs_to :sales_invoice, optional: true
  has_many :gift_vouchers, -> { order(:id) }, dependent: :restrict_with_error, inverse_of: :order

  has_one_attached :logo
  has_secure_token :access_token

  normalizes :company_name, :contact_name, :street, :postal_code, :city, with: ->(v) { v.to_s.squish }
  normalizes :contact_email, with: ->(v) { v.to_s.strip.downcase }
  normalizes :vat_number, with: ->(v) { NumeroTva.normalize(v).to_s }
  normalizes :country, with: ->(v) { v.to_s.strip.upcase.presence || "BE" }
  normalizes :message, with: ->(v) { v.to_s.strip }

  validates :status, inclusion: { in: STATUSES }
  validates :company_name, presence: true, length: { maximum: 160 }
  validates :contact_name, presence: true, length: { maximum: 120 }
  validates :contact_email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :street, :postal_code, :city, presence: true
  validates :country, format: { with: /\A[A-Z]{2}\z/ }
  validates :illustration, inclusion: { in: GiftVoucher::ILLUSTRATIONS }
  validates :message, length: { maximum: 600 }
  validates :discount_percent, numericality: { only_integer: true, in: 0..50 }
  validate :vat_number_valid
  validate :vat_number_registered, on: :create
  validate :logo_acceptable

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def ordered? = status == "ordered"
  def invoiced? = status == "invoiced"
  def paid? = status == "paid"
  def cancelled? = status == "cancelled"

  # Une ligne de commande : `quantity` bons de `places` places d'un type.
  Item = Data.define(:kind, :places, :quantity, :unit_cents) do
    def total_cents = unit_cents * quantity
    def vat_rate = kind.vat_rate
    # 2026-12-15, Michael : les entreprises lisent des montants HTVA. Les prix
    # restent TVAC (au cent près, comme la facture en prix TTC) ; le HT s'en tire.
    def unit_excl_vat_cents = VatSplit.from_gross(unit_cents, vat_rate).first
    def total_excl_vat_cents = VatSplit.from_gross(total_cents, vat_rate).first
  end

  # Ventilation par taux, comme la facture en prix TTC : [{ rate:, base_cents:, vat_cents: }].
  def vat_breakdown
    items.group_by(&:vat_rate).map do |rate, group|
      base, vat = VatSplit.from_gross(group.sum(&:total_cents), rate)
      { rate: rate, base_cents: base, vat_cents: vat }
    end.sort_by { -_1[:rate].to_s.to_d }
  end

  def total_excl_vat_cents = vat_breakdown.sum { _1[:base_cents] }

  # Le prix d'UN bon de `places` places d'un type, remise comprise (TVAC).
  def self.voucher_price(kind, places, discount_percent)
    (kind.price_for(places) * (100 - discount_percent.to_i) / 100.0).round
  end

  # La commande publique. `items` : [{ kind_id:, places:, quantity: }]. Les prix
  # viennent TOUJOURS des types de bon et du palier du hub, jamais du formulaire.
  def self.place!(hub:, items:, logo: nil, **attrs)
    kinds = hub.gift_voucher_kinds.active.index_by(&:id)
    wanted = Array(items).filter_map do |item|
      kind = kinds[item[:kind_id].to_i]
      places = Integer(item[:places].to_s, exception: false)
      quantity = Integer(item[:quantity].to_s, exception: false).to_i
      next unless kind && quantity.positive? && kind.places_offered.include?(places)

      [ kind, places, quantity ]
    end
    count = wanted.sum(&:last)
    raise Refused, I18n.t("gift_vouchers.business.errors.empty") if count.zero?
    raise Refused, I18n.t("gift_vouchers.business.errors.too_many", max: MAX_VOUCHERS) if count > MAX_VOUCHERS

    discount = hub.gift_voucher_discount_for(count)
    transaction do
      order = new(hub: hub, discount_percent: discount, **attrs)
      order.logo.attach(logo) if logo.present?
      order.save!
      wanted.each do |kind, places, quantity|
        amount = voucher_price(kind, places, discount)
        quantity.times do
          order.gift_vouchers.create!(
            hub: hub, kind: kind, places: places, amount_cents: amount, unit_price_cents: amount / places,
            buyer_name: order.company_name, buyer_email: order.contact_email, recipient_name: "",
            message: order.message, illustration: order.illustration, delivery: "buyer"
          )
        end
      end
      order.update!(total_cents: order.gift_vouchers.sum(:amount_cents))
      order
    end
  end

  # Les lignes de la commande, regroupées par type et par nombre de places.
  def items
    gift_vouchers.includes(:kind).group_by { [ _1.gift_voucher_kind_id, _1.places ] }.map do |(_, places), vouchers|
      Item.new(kind: vouchers.first.kind, places: places, quantity: vouchers.size, unit_cents: vouchers.first.amount_cents)
    end
  end

  def vouchers_count = gift_vouchers.size

  # ── LA FACTURE ─────────────────────────────────────────────────────────────

  # Émet la facture et l'envoie. Idempotent : un brouillon déjà créé est repris,
  # une facture déjà émise n'est pas réémise. Rend la facture.
  def invoice!(user = nil)
    raise Refused, I18n.t("gift_vouchers.business.errors.cancelled") if cancelled?
    return sales_invoice if paid?

    invoice = with_lock do
      self.contact ||= find_or_create_contact!
      draft = sales_invoice || build_invoice
      update!(sales_invoice: draft, contact: contact)
      draft
    end

    unless invoice.issued?
      invoice.revenue_category = GiftVoucher::REVENUE_CATEGORY
      begin
        invoice.issue!(user)
      rescue SalesInvoice::NotIssuable => e
        update_columns(invoice_error: e.message.to_s.truncate(2000), updated_at: Time.current)
        return invoice
      end
    end
    update!(status: "invoiced", invoiced_at: invoiced_at || Time.current, invoice_error: nil) if ordered?
    send_invoice!(invoice, user)
    invoice
  end

  # La facture est payée : chaque bon reçoit son code, actif un an, et tous
  # partent à la personne de contact. Idempotent.
  def fulfil!(now: Time.current)
    done = with_lock do
      next false unless ordered? || invoiced?

      gift_vouchers.each { |voucher| voucher.issue_for_order!(now: now) }
      update!(status: "paid", paid_at: now)
      true
    end
    GiftVoucherOrderMailer.vouchers(self).deliver_later if done
    done
  end

  # Commande abandonnée, avant paiement. La facture émise reste : l'équipe la
  # crédite dans l'Administratif (une facture émise ne se supprime pas).
  def cancel!
    with_lock do
      raise Refused, I18n.t("gift_vouchers.business.errors.already_paid") if paid?

      gift_vouchers.each { |voucher| voucher.cancel! unless voucher.cancelled? }
      draft = sales_invoice if sales_invoice&.draft?
      update!(status: "cancelled", sales_invoice: (draft ? nil : sales_invoice))
      draft&.destroy!
    end
  end

  # Les commandes dont la facture a pour recette `revenue` (le rapprochement).
  def self.paid_by(revenue)
    joins(:sales_invoice).where(sales_invoices: { revenue_id: revenue.id }, status: %w[ordered invoiced])
  end

  def invoice_title = I18n.t("gift_vouchers.business.invoice_title", company: company_name)

  def discount? = discount_percent.positive?

  private

  def build_invoice
    invoice = hub.sales_invoices.new(
      structure: Structure.default_for(hub), contact: contact, pole: hub.poles.find_by(canonical_key: "academy"),
      title: invoice_title, prices_include_vat: true
    )
    invoice.revenue_category = GiftVoucher::REVENUE_CATEGORY
    items.each_with_index do |item, index|
      description = I18n.t("gift_vouchers.business.invoice_line", kind: item.kind.name, count: item.places)
      description += I18n.t("gift_vouchers.business.invoice_discount", percent: discount_percent) if discount?
      invoice.lines.build(description: description, quantity: item.quantity, unit_price_cents: item.unit_cents,
                          vat_rate: item.kind.vat_rate, position: index)
    end
    invoice.save!
    invoice
  end

  # L'entreprise dans les Contacts : retrouvée par son numéro de TVA, sinon par
  # sa raison sociale, sinon créée (avec l'e-mail de la personne de contact, où
  # partira la facture sans Peppol, s'il n'est pas déjà celui d'un autre contact).
  def find_or_create_contact!
    organisations = hub.contacts.organisations
    found = (organisations.find_by(vat_number: vat_number) if vat_number.present?) ||
            organisations.where("LOWER(BTRIM(organisation_name)) = ?", company_name.downcase).first
    if found
      found.update!(vat_number: vat_number) if found.vat_number.blank? && vat_number.present?
      found.update!(street: street, postal_code: postal_code, city: city, country: country) if found.street.blank?
      found.update!(email: contact_email) if found.email.blank? && !hub.contacts.where.not(id: found.id).exists?(email: contact_email)
      return found
    end

    hub.contacts.create!(
      kind: "organisation", organisation_name: company_name, vat_number: vat_number.presence,
      street: street, postal_code: postal_code, city: city, country: country,
      email: (contact_email unless hub.contacts.exists?(email: contact_email))
    )
  end

  # L'envoi suit les règles de l'Administratif : Peppol si l'entreprise y est,
  # sinon e-mail. Un envoi impossible ou raté n'empêche rien : la facture est
  # émise, l'équipe l'envoie depuis l'Administratif, `invoice_error` dit pourquoi.
  def send_invoice!(invoice, user)
    return if invoice.sent?

    delivery = SalesInvoiceDelivery.new(invoice)
    if delivery.sendable?
      delivery.deliver!(user)
    else
      update_columns(invoice_error: delivery.blockers.join(" "), updated_at: Time.current)
    end
  rescue StandardError => e
    raise if e.is_a?(ActiveRecord::ActiveRecordError)

    update_columns(invoice_error: e.message.to_s.truncate(2000), updated_at: Time.current)
  end

  def vat_number_valid
    errors.add(:vat_number, :invalid) if vat_number.present? && !NumeroTva.valid?(vat_number)
  end

  # 2026-12-15, Michael : « éviter toute erreur à l'envoi via Peppol ». Un
  # numéro bien formé mais inactif au registre européen est refusé ; si VIES ne
  # répond pas (`found: nil`), on n'empêche pas la commande.
  def vat_number_registered
    return if vat_number.blank? || errors.include?(:vat_number)
    errors.add(:vat_number, :not_in_vies) if VatLookup.call(vat_number)&.dig(:found) == false
  end

  def logo_acceptable
    return unless logo.attached?

    errors.add(:logo, :invalid_type) unless LOGO_TYPES.include?(logo.blob.content_type)
    errors.add(:logo, :too_big) if logo.blob.byte_size > LOGO_MAX_BYTES
  end
end
