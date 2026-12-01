# Administratio · Comptoir (8.3b) — une VENTE au comptoir. Une vente finalisée :
#   1. fige son total TTC (somme des lignes) ;
#   2. décrémente le stock des produits vendus ;
#   3. génère sa/ses RECETTE(S) (`Revenue`, une par taux de TVA) — et, si payée en
#      espèces, le mouvement de caisse — EN RÉUTILISANT le bookkeeping existant des
#      recettes (`Revenue#sync_cash_movement`). Aucune double implémentation de caisse.
#
# Le prix des lignes est TTC (prix rayon) : la recette est saisie TVA comprise, sa
# TVA se déduit du TTC et le TTC encaissé reste exact au cent (VatSplit). Référentiel hub-scopé (patron finances, EXCLU API).
#
# Une vente se CORRIGE (Michael, 2026-10-21) : infos, articles (libellé, quantité,
# prix TTC, taux de TVA), lignes ajoutées ou retirées. La correction suit la vente
# partout, dans la même transaction : stock (écart seulement), recette(s) de chaque
# taux — modifiées en place, donc journalisées et gardant leur numéro de pièce —,
# caisse (via la recette). Elle est REFUSÉE quand la règle comptable l'interdit :
# exercice clôturé (avant ou après la correction), ou recette rapprochée d'un
# mouvement dont le montant, le taux ou le moyen de paiement changerait.
#
# L'acheteur est soit anonyme (« vente comptoir », avec au plus un nom en texte),
# soit un CONTACT du hub, reporté sur la recette.
module Shop
  class Sale < ApplicationRecord
    self.table_name = "shop_sales"
    require "bigdecimal"
    require "bigdecimal/util"

    # Aligné sur Revenue::PAYMENT_METHODS : aucune conversion à la génération.
    PAYMENT_METHODS = %w[cash bank_transfer bank_card other].freeze
    REVENUE_CATEGORY = "Ventes comptoir"

    DELETION_REASON = "Vente du comptoir supprimée"
    UPDATE_REASON = "Vente du comptoir corrigée : ce taux n'y figure plus"

    belongs_to :hub
    scope_regime :hub # ISC-204
    belongs_to :contact, optional: true
    has_many :items, class_name: "Shop::SaleItem", foreign_key: :shop_sale_id,
             inverse_of: :sale, dependent: :destroy, autosave: true
    # Pas de `dependent: :destroy` : supprimée en cascade, une recette passerait
    # sa garde (exercice, rapprochement) et son journal. `remove_revenues!` les
    # supprime une à une, avec motif.
    has_many :revenues, class_name: "::Revenue", foreign_key: :shop_sale_id,
             inverse_of: :shop_sale

    accepts_nested_attributes_for :items, allow_destroy: true,
                                  reject_if: ->(attrs) { attrs[:id].blank? && attrs[:quantity].to_i <= 0 }

    # Leviers d'import : le stock importé reflète DÉJÀ les ventes passées (ne pas
    # re-décrémenter) ; on ne génère pas de recette si le legacy la comptabilisait
    # déjà séparément (jamais le cas au snapshot réel — cf. Legacy::Shop::SaleImporter).
    attr_accessor :skip_stock_decrement, :skip_revenue_generation

    validates :sold_at, presence: true
    validates :payment_method, inclusion: { in: PAYMENT_METHODS }
    validate :has_at_least_one_item
    validate :contact_in_hub
    validate :fiscal_year_must_be_open, on: :update
    validate :reconciled_revenues_untouched, on: :update

    after_create :finalize!
    before_update :capture_stock_before
    after_update :resync!

    scope :recent, -> { order(sold_at: :desc, id: :desc) }

    def total_euros = total_cents / 100.0

    # Résumé lisible d'une vente (« 2× Pommier, 1× Terreau »).
    def summary
      parts = items.map { |i| "#{i.quantity}× #{i.product_name}" }
      parts.size <= 3 ? parts.join(", ") : "#{parts.first(2).join(", ")} +#{parts.size - 2}"
    end

    def revenue_name = "Vente comptoir · #{summary}".truncate(120)

    # L'acheteur tel qu'on le lit : le contact, sinon le nom saisi, sinon rien
    # (vente comptoir anonyme).
    def buyer_name = contact&.display_name.presence || customer_label.presence

    # Ventilation par taux : { "6" => { ttc:, ht:, tva: } } — le même calcul que la
    # recette (HT déduit du TTC, VatSplit), pour l'afficher avant de valider.
    def vat_breakdown
      live_items.group_by { |i| item_rate(i) }.to_h do |rate, group|
        ttc = group.sum { |i| item_total(i) }
        ht, tva = VatSplit.from_gross(ttc, rate)
        [ rate, { ttc: ttc, ht: ht, tva: tva } ]
      end
    end

    # L'exercice clôturé qui fige la vente (sa structure, sa date), s'il y en a un.
    def closed_fiscal_year = FiscalYear.closed_covering(fiscal_structure_id, sold_at_in_database || sold_at)
    def fiscal_locked? = closed_fiscal_year.present?
    def reconciled? = revenues.any? { |r| r.reconciled_transactions.exists? }

    private

    def live_items = items.reject(&:marked_for_destruction?)
    def item_rate(item) = (item.vat_rate.presence || item.product&.vat_rate).to_s
    def item_total(item) = item.quantity.to_i * (item.unit_price_cents || item.product&.price_cents).to_i

    def fiscal_structure_id
      revenues.first&.structure_id || Structure.default_for(hub)&.id
    end

    def contact_in_hub
      errors.add(:contact, :invalid) if contact && contact.hub_id != hub_id
    end

    # Même verrou que les pièces (FiscalYearGuarded) : ni la date d'avant ni celle
    # d'après ne tombent dans un exercice clôturé. La recette refuserait de toute
    # façon ; on le dit ici, en clair, avant de toucher au stock.
    def fiscal_year_must_be_open
      [ sold_at_in_database, sold_at ].compact.uniq.each do |date|
        year = FiscalYear.closed_covering(fiscal_structure_id, date)
        next unless year
        errors.add(:base, :fiscal_year_closed, label: year.label, structure: year.structure.name)
        break
      end
    end

    # Une recette rapprochée est prouvée par un mouvement : son montant, son taux et
    # son moyen de paiement ne bougent plus tant que le rapprochement tient. Les
    # infos (date, acheteur, note, libellés) restent libres.
    def reconciled_revenues_untouched
      reconciled = revenues.select { |r| r.reconciled_transactions.exists? }
      return if reconciled.empty?

      breakdown = vat_breakdown
      moved = will_save_change_to_payment_method? ||
        breakdown.keys.sort != revenues.map(&:vat_rate).sort ||
        reconciled.any? { |r| breakdown.dig(r.vat_rate, :ttc) != r.total_incl_vat_cents }
      errors.add(:base, I18n.t("administratio.sales.err_reconciled")) if moved
    end

    def has_at_least_one_item
      errors.add(:base, I18n.t("administratio.sales.err_no_item")) if items.reject(&:marked_for_destruction?).empty?
    end

    def capture_stock_before
      @stock_before = items_quantities_in_database
      self.total_cents = live_items.sum { |i| item_total(i) }
    end

    def items_quantities_in_database
      Shop::SaleItem.where(shop_sale_id: id).where.not(shop_product_id: nil)
        .group(:shop_product_id).sum(:quantity)
    end

    # Après la sauvegarde des lignes (autosave passe avant ce callback) : le stock
    # bouge de l'ÉCART, puis les recettes suivent la vente.
    def resync!
      adjust_stock! unless skip_stock_decrement
      sync_revenues! unless skip_revenue_generation
    end

    def adjust_stock!
      before = @stock_before || {}
      after = items_quantities_in_database
      (before.keys | after.keys).each do |product_id|
        delta = after.fetch(product_id, 0) - before.fetch(product_id, 0)
        next if delta.zero?
        Shop::Product.where(id: product_id, hub_id: hub_id)
          .update_all([ "stock_quantity = stock_quantity - ?, updated_at = ?", delta, Time.current ])
      end
    end

    # Une recette par taux, MODIFIÉE en place quand elle existe (son numéro de pièce
    # et son journal la suivent) ; un taux nouveau reprend d'abord une recette dont
    # le taux a disparu, sinon en crée une ; ce qui reste est supprimé avec motif.
    def sync_revenues!
      groups = vat_breakdown
      existing = revenues.to_a
      matched = existing.select { |r| groups.key?(r.vat_rate) }
      spare = existing - matched
      groups.each do |rate, amounts|
        revenue = matched.find { |r| r.vat_rate == rate } || spare.shift || revenues.build(hub: hub, origine_interne: "comptoir",
          category: REVENUE_CATEGORY, status: "received")
        revenue.assign_attributes(revenue_attributes(rate, amounts[:ttc]))
        save_revenue!(revenue)
      end
      spare.each do |revenue|
        revenue.deletion_reason = UPDATE_REASON
        destroy_revenue!(revenue)
      end
      revenues.reset
    end

    def revenue_attributes(rate, ttc)
      { name: revenue_name, payment_method: payment_method, vat_rate: rate,
        vat_included: true, total_incl_vat_cents: ttc, date: sold_at, received_at: sold_at,
        contact_id: contact_id }
    end

    def save_revenue!(revenue)
      return if revenue.save
      errors.add(:base, revenue.errors.full_messages.to_sentence)
      raise ActiveRecord::RecordInvalid, self
    end

    def destroy_revenue!(revenue)
      return if revenue.destroy
      errors.add(:base, revenue.errors.full_messages.to_sentence)
      raise ActiveRecord::RecordInvalid, self
    end

    # Supprimer la vente supprime ses recettes une à une — garde d'exercice et de
    # rapprochement, motif au journal — AVANT ses lignes (restauration du stock).
    def remove_revenues!
      revenues.each do |revenue|
        revenue.deletion_reason = DELETION_REASON
        next if revenue.destroy
        errors.add(:base, revenue.errors.full_messages.to_sentence)
        throw :abort
      end
    end

    # Exécuté dans la transaction de création (after_create) : atomique avec la vente.
    def finalize!
      update_column(:total_cents, items.sum { |i| i.total_cents.to_i })
      decrement_stock! unless skip_stock_decrement
      generate_revenues! unless skip_revenue_generation
    end

    def decrement_stock!
      items.each do |item|
        next unless item.product
        item.product.update_columns(
          stock_quantity: item.product.stock_quantity.to_i - item.quantity.to_i,
          updated_at: Time.current
        )
      end
    end

    # Une recette par TAUX de TVA présent dans la vente (les ventes réelles sont
    # homogènes → une seule). Chaque recette cash crédite la caisse via son propre
    # callback (bookkeeping existant). TTC = somme des lignes du groupe.
    def generate_revenues!
      items.group_by(&:vat_rate).each do |rate, group|
        ttc = group.sum { |i| i.total_cents.to_i }
        revenues.create!(
          hub: hub, name: revenue_name, category: REVENUE_CATEGORY, status: "received",
          payment_method: payment_method, vat_rate: rate,
          vat_included: true, total_incl_vat_cents: ttc, # le TTC encaissé fait foi
          date: sold_at, received_at: sold_at, origine_interne: "comptoir", contact_id: contact_id
        )
      end
    end

    def restore_stock!
      items.each do |item|
        next unless item.product
        item.product.update_columns(
          stock_quantity: item.product.stock_quantity.to_i + item.quantity.to_i,
          updated_at: Time.current
        )
      end
    end
    # Restaurer le stock à la suppression (miroir du décrément) AVANT que
    # `dependent: :destroy` n'efface les lignes.
    before_destroy :restore_stock!, prepend: true
    # Déclaré APRÈS (prepend) : passe donc en premier — une recette refusée
    # n'a pas encore rendu le stock.
    before_destroy :remove_revenues!, prepend: true
  end
end
