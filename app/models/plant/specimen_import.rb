module Plant
  # Import des plants réellement mis en terre, depuis l'export de l'ancienne app.
  #
  # Le pont entre les deux bases est le NOM SCIENTIFIQUE — les identifiants n'ont
  # aucun rapport d'une base à l'autre. `legacy_id` ne sert qu'à l'idempotence :
  # rejouer l'import met à jour, il ne duplique jamais.
  #
  # Ce qui ne se rattache pas est COMPTÉ et NOMMÉ, jamais avalé : un import qui
  # perd des lignes en silence est pire qu'un import qui échoue.
  class SpecimenImport
    Result = Struct.new(:imported, :unmatched, keyword_init: true) do
      def unmatched_rows = unmatched.values.sum
      def to_s = "#{imported} spécimens · #{unmatched_rows} lignes non rattachées"
    end

    def self.call(rows) = new(rows).call

    def initialize(rows)
      @rows = rows
    end

    def call
      species = index(::Plant::Species)
      varieties = index(::Plant::Variety)
      imported = 0
      unmatched = Hash.new(0)

      @rows.each do |row|
        species_id = species[key(row["species_latin_name"])]
        if species_id.nil?
          unmatched[row["species_latin_name"].to_s] += 1
          next
        end

        upsert(row, species_id, varieties[key(row["variety_latin_name"])])
        imported += 1
      end

      Result.new(imported: imported, unmatched: unmatched)
    end

    private

    def index(model) = model.pluck(:latin_name, :id).to_h { |name, id| [ key(name), id ] }

    def key(name) = name.to_s.strip.downcase

    def upsert(row, species_id, variety_id)
      specimen = ::Plant::Specimen.find_or_initialize_by(legacy_id: row["legacy_id"].to_s.presence)
      specimen.assign_attributes(
        species_id: species_id, variety_id: variety_id,
        name: row["name"].to_s, planted_on: row["planting_date"],
        health_status: row["health_status"].to_s, status: row["status"].to_s,
        quantity: row["quantity"], location_name: row["location_name"].to_s,
        zone_name: row["zone_name"].to_s, nursery_source: row["nursery_source"].to_s,
        altitude: row["altitude"], notes: row["notes"].to_s
      )
      specimen.save!
    end
  end
end
