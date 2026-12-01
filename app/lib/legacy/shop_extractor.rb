module Legacy
  # 8.3b (M.4) — EXTRACTION du comptoir legacy (shop_products / shop_sales /
  # shop_sale_items) vers les collections attendues par les importeurs. Pass-through
  # SELECT * (patron AdministratioExtractor). Les tables shop n'ont PAS de deleted_at
  # au schéma legacy → aucune ligne à exclure. Les lignes de vente sont pré-jointes à
  # leur vente (agrégées par shop_sale_id) comme les allocations de dépense.
  class ShopExtractor
    def initialize(connection: PlantExtractor.legacy_connection)
      @connection = connection
    end

    def collections
      {
        products: rows("SELECT * FROM shop_products ORDER BY id"),
        sales:    sales_with_items
      }
    end

    private

    def sales_with_items
      items = rows("SELECT * FROM shop_sale_items ORDER BY id").group_by { |i| i[:shop_sale_id] }
      rows("SELECT * FROM shop_sales ORDER BY id").map { |sale| sale.merge(items: items.fetch(sale[:id], [])) }
    end

    def rows(sql)
      @connection.select_all(sql).to_a.map(&:symbolize_keys)
    end
  end
end
