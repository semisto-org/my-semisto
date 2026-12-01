module Legacy
  # Phase 7.4 — EXTRACTION du catalogue botanique de l'ancienne app (`~/code/terranova`,
  # tables `plant_*`) vers la forme attendue par `Legacy::PlantImporter#run`.
  #
  # Les annexes legacy portent DÉJÀ `target_type` / `target_id` (polymorphe) et les
  # sous-tables les mêmes noms de colonnes que les importeurs lisent → l'extraction
  # est un pass-through : `SELECT *` par table, symbolisation des clés. Aucune
  # transformation métier ici (elle vit dans les importeurs, écriture via modèle).
  #
  # Connexion : pool dédié isolé de l'app, via `LEGACY_DATABASE_URL` (un dump ou une
  # réplica en lecture seule de l'ancienne base). La connexion est injectable pour
  # les tests (aucune vraie base requise).
  #
  #   Legacy::PlantImporter.new.run(**Legacy::PlantExtractor.new.collections)
  class PlantExtractor
    # clé importer → table legacy, dans l'ordre de dépendance.
    TABLES = {
      contributors: "plant_contributors",
      genera:       "plant_genera",
      species:      "plant_species",
      varieties:    "plant_varieties",
      common_names: "plant_common_names",
      references:   "plant_references",
      photos:       "plant_photos",
      notes:        "plant_notes"
    }.freeze

    def initialize(connection: self.class.legacy_connection)
      @connection = connection
    end

    # Toutes les collections, prêtes pour `Legacy::PlantImporter#run(**collections)`.
    def collections
      TABLES.transform_values { |table| rows(table) }
    end

    private

    def rows(table)
      # `SELECT *` : les importeurs ne piochent que les colonnes utiles ; les extras
      # (notion_id, timestamps…) sont ignorés côté import.
      @connection.select_all("SELECT * FROM #{table}").to_a.map(&:symbolize_keys)
    end

    # Connexion legacy dédiée (pool isolé). Établie paresseusement à partir de
    # LEGACY_DATABASE_URL — jamais au chargement de classe (l'URL peut être absente).
    #
    # ⚠️ Ne PAS tester `LegacyConnection.connected?` : une classe abstraite sans
    # pool propre remonte au pool de l'app parente → répond true et interroge la
    # MAUVAISE base (bug débusqué au premier run réel, 2026-07-06). Le bon signal :
    # le pool est à NOUS quand connection_specification_name est celui de la classe
    # (posé par establish_connection), pas celui hérité d'ActiveRecord::Base.
    def self.legacy_connection
      url = ENV["LEGACY_DATABASE_URL"].presence
      raise ArgumentError, "LEGACY_DATABASE_URL manquant — fournir un dump/réplica de l'ancienne app." if url.nil?

      unless LegacyConnection.connection_specification_name == LegacyConnection.name
        LegacyConnection.establish_connection(url)
      end
      LegacyConnection.connection
    end

    # Base abstraite pour un pool de connexion distinct de l'application.
    class LegacyConnection < ActiveRecord::Base
      self.abstract_class = true
    end
  end
end
