module Legacy
  # P.1 — EXTRACTION de la pépinière de l'ancienne app vers la forme attendue par
  # `Legacy::NurserioImporter#run`. Pass-through `SELECT *` par table (patron
  # PlantExtractor/AdministratioExtractor) : aucune transformation métier ici, elle
  # vit dans les importeurs (écriture via modèle). Connexion injectable pour les tests
  # (aucune vraie base requise — les importeurs sont testés avec des lignes synthétiques).
  #
  # Les importeurs ne piochent que les colonnes utiles ; les extras sont ignorés. Les
  # noms de colonnes legacy réels seront confirmés au branchement de la vraie base
  # (LEGACY_DATABASE_URL) — le mapping est isolé dans chaque sous-importeur.
  class NurserioExtractor
    # clé importer → table legacy, dans l'ordre de dépendance.
    TABLES = {
      sites:         "nursery_nurseries",
      containers:    "nursery_containers",
      stock_batches: "nursery_stock_batches",
      orders:        "nursery_orders",
      order_lines:   "nursery_order_lines"
    }.freeze

    def initialize(connection: PlantExtractor.legacy_connection)
      @connection = connection
    end

    def collections
      TABLES.transform_values { |table| rows(table) }
    end

    private

    def rows(table)
      @connection.select_all("SELECT * FROM #{table} ORDER BY id").to_a.map(&:symbolize_keys)
    end
  end
end
