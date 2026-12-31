# v2 : les PRODUITS du comptoir en React (`/app/administration/products`), tels
# que l'écran v1 `Administratio::ProductsController#index` les compose : tout le
# catalogue du hub (un produit n'a pas d'exercice), trié par nom, le stock et sa
# valeur au prix TTC en pied, et les colonnes choisies par la personne
# (`Administratio::TableColumns`, table « products »). Lecture pure.
class Administratio::ProductsView
  TABLE = "products".freeze
  D = Administratio::ExpensesView

  attr_reader :hub, :user

  def initialize(hub:, user:)
    @hub, @user = hub, user
  end

  def as_json(*)
    products = hub.shop_products.ordered.to_a
    {
      colonnes: D.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      lignes: products.map { |p| self.class.ligne(p) },
      total: products.size,
      totaux: { stock: products.sum { |p| p.stock_quantity.to_i }, value: products.sum { |p| self.class.valeur(p) } },
      options: self.class.options(hub)
    }
  end

  # Les listes des cellules et du formulaire : les taux du hub, les types de stock.
  def self.options(hub)
    {
      rate: hub.vat_rate_options.map { |r| { cle: r.to_s, libelle: H.vat_rate_label(r) } },
      types_stock: Shop::Product::STOCK_KINDS.map { |k| { cle: k, libelle: I18n.t("administratio.products.stock_kind_label.#{k}") } },
      states: [ { cle: "true", libelle: I18n.t("administratio.products.active") }, { cle: "false", libelle: I18n.t("administratio.products.inactive") } ],
      default_rate: hub.default_vat_rate.to_s
    }
  end

  # La valeur du stock au prix TTC (un stock négatif ne vaut rien), comme la v1.
  def self.valeur(p) = p.price_cents.to_i * [ p.stock_quantity.to_i, 0 ].max

  def self.ligne(p)
    {
      id: p.id,
      name: p.name,
      sku: p.sku.presence,
      vat_rate: H.vat_rate_label(p.vat_rate),
      price: p.price_cents.to_i,
      stock: p.stock_quantity.to_i,
      in_stock: p.in_stock?,
      value: valeur(p),
      stock_kind: I18n.t("administratio.products.stock_kind_label.#{p.stock_kind}"),
      active: p.active?,
      description: p.description.presence,
      # Les valeurs brutes que les cellules et le formulaire rouvrent.
      valeurs: {
        name: p.name.to_s,
        sku: p.sku.to_s,
        price_euros: D.saisie(p.price_cents.to_i),
        vat_rate: p.vat_rate.to_s,
        stock_quantity: p.stock_quantity.to_i.to_s,
        stock_kind: p.stock_kind.to_s,
        active: p.active?.to_s,
        description: p.description.to_s
      }
    }
  end

  H = ApplicationController.helpers
end
