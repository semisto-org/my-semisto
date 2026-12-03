# UN DÉBOUCHÉ SEMOS (epic #826 phase 7, D17, D19, D21, D26, D29, ISC-1607).
#
# Ce qu'un pôle vend en Semos à ses membres : un godet de la pépinière-école,
# une journée de module, une visite de jardin-forêt. L'achat crédite le
# portefeuille du pôle (D21), qui le détruit en fin de mois (D27).
#
# LES PLAFONDS (D19) bornent ce que l'ASBL promet :
#   - `member_yearly_cap` : unités par membre et par année civile. Avec
#     `pole_wide_cap`, le plafond est COMMUN à tous les débouchés du pôle qui le
#     partagent (« 30 plants par an », godets et fruitiers confondus) ;
#   - `stock` : ce qui reste à vendre en Semos (« 3 places par session »).
#     Vide = sans limite (les excédents de fin de saison) ;
#   - `available_from` / `available_until` : la fenêtre de vente (« les places
#     non vendues 15 jours avant la session »).
#
# Un débouché ne se détruit pas une fois vendu : on le retire de la vente
# (`active: false`), ses bons gardent leur titre et leur prix.
class SemosOutlet < ApplicationRecord
  belongs_to :hub
  scope_regime :hub
  belongs_to :pole
  belongs_to :created_by, class_name: "User", optional: true
  # 2026-10-28 (Michael) — un débouché « visite » : un type d'activité et un
  # montant en euros. Chaque unité achetée crée un code promo à usage unique,
  # valable pour toute activité de ce type (`Semos::Purchase`).
  belongs_to :training_type, optional: true
  has_many :redemptions, class_name: "SemosRedemption", foreign_key: :outlet_id, dependent: :restrict_with_error

  validates :title, presence: true, length: { maximum: 120 }
  # The columns are int4: above that bound a save would raise
  # ActiveModel::RangeError (a 500). The bound makes it a refusal instead.
  INT4_MAX = 2_147_483_647
  validates :price_cents, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: INT4_MAX }
  validates :member_yearly_cap, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: INT4_MAX }, allow_nil: true
  validates :stock, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: INT4_MAX }, allow_nil: true
  validates :promo_amount_cents, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: INT4_MAX }, allow_nil: true
  validates :promo_amount_cents, presence: true, if: :training_type_id
  validates :training_type_id, presence: true, if: :promo_amount_cents
  validate :pole_in_same_hub
  validate :training_type_in_same_hub
  validate :window_in_order

  scope :ordered, -> { joins(:pole).order("poles.position", "poles.id", :position, :id) }
  scope :active, -> { where(active: true) }

  # En vente aujourd'hui : actif, dans sa fenêtre. Le stock et les plafonds se
  # vérifient au moment de l'achat, pour la personne qui achète.
  scope :on_sale, ->(on = Date.current) {
    active.where("available_from IS NULL OR available_from <= ?", on)
          .where("available_until IS NULL OR available_until >= ?", on)
  }

  # Le catalogue ratifié le 2026-09-20 (D29) : ce que « Poser le catalogue
  # ratifié » crée, RETIRÉ DE LA VENTE, pour que chaque pôle relise ses prix et
  # ses stocks avant d'ouvrir. Les clés de pôle sont les clés canoniques.
  RATIFIED_2026_09_20 = [
    { pole: "nursery", key: "young_plant", price_cents: 100, member_yearly_cap: 30, pole_wide_cap: true },
    { pole: "nursery", key: "fruit_tree", price_cents: 300, member_yearly_cap: 30, pole_wide_cap: true },
    { pole: "nursery", key: "surplus", price_cents: 100 },
    { pole: "academy", key: "training_day", price_cents: 300, stock: 3 },
    { pole: "academy", key: "visit", price_cents: 200 }
  ].freeze

  # Crée les débouchés ratifiés qui manquent, pour les pôles que le hub a.
  # Idempotent (sur le titre). Renvoie les débouchés créés.
  def self.seed_ratified!(hub, actor: nil)
    poles = hub.poles.where(canonical_key: RATIFIED_2026_09_20.map { _1[:pole] }).index_by(&:canonical_key)
    RATIFIED_2026_09_20.each_with_index.filter_map do |item, index|
      pole = poles[item[:pole]] or next
      title = I18n.t("semos.outlets.ratified.#{item[:key]}.title")
      next if hub.semos_outlets.exists?(pole: pole, title: title)
      hub.semos_outlets.create!(
        pole: pole, title: title, description: I18n.t("semos.outlets.ratified.#{item[:key]}.description"),
        price_cents: item[:price_cents], member_yearly_cap: item[:member_yearly_cap],
        pole_wide_cap: item.fetch(:pole_wide_cap, false), stock: item[:stock],
        active: false, position: index, created_by: actor
      )
    end
  end

  def on_sale?(on = Date.current)
    active? && (available_from.nil? || available_from <= on) && (available_until.nil? || available_until >= on)
  end

  def sold_out? = !stock.nil? && stock.zero?

  # Cet achat donne-t-il des codes promo ?
  def promo_voucher? = training_type_id.present? && promo_amount_cents.present?

  # Les débouchés dont les achats comptent dans le plafond de celui-ci.
  def cap_siblings
    return self.class.where(id: id) unless pole_wide_cap?
    self.class.where(pole_id: pole_id, pole_wide_cap: true)
  end

  # Unités déjà prises par ce membre cette année, bons annulés exclus.
  def units_taken_by(member, on: Date.current)
    SemosRedemption.where(member_id: member.id, outlet_id: cap_siblings.select(:id))
                   .where.not(status: "cancelled")
                   .where(created_at: on.beginning_of_year.beginning_of_day..on.end_of_year.end_of_day)
                   .sum(:quantity)
  end

  # Ce que ce membre peut encore prendre (nil = sans limite), plafond et stock.
  def remaining_for(member, on: Date.current)
    limits = []
    limits << [ member_yearly_cap - units_taken_by(member, on: on), 0 ].max if member_yearly_cap
    limits << stock unless stock.nil?
    limits.min
  end

  private

  def pole_in_same_hub
    errors.add(:pole_id, :invalid) if pole && pole.hub_id != hub_id
  end

  def training_type_in_same_hub
    errors.add(:training_type_id, :invalid) if training_type && training_type.hub_id != hub_id
  end

  def window_in_order
    return unless available_from && available_until && available_until < available_from
    errors.add(:available_until, :invalid)
  end
end
