# ISC-1387/1393 (#1326) — LA SCÈNE TELLE QU'ELLE A ÉTÉ PUBLIÉE.
#
# Ce qui rend la carte publique vient d'ICI, et d'ici seulement : le `snapshot`
# de la version publiée. Aucun enfant vivant de la scène n'est lu — ajouter un
# plant au plan après la publication ne change pas la page, et c'est la
# propriété qu'on veut d'une adresse qu'on a communiquée.
#
# Deux exceptions, nommées : le FOND (une image, que le snapshot ne fige pas —
# décision D9) et le CATALOGUE BOTANIQUE (la fiche d'une espèce s'enrichit avec
# le temps, et c'est voulu : le plan est figé, pas la connaissance).
class PublishedPlanScene
  # Le marqueur d'un plant, tel que la carte publique le connaît : un numéro,
  # une position, une strate, un nom. Rien de plus — pas de prix, pas d'auteur.
  Marker = Struct.new(:number, :x, :y, :strata, :name, :common_name, :variety_id, :harvest_months, keyword_init: true) do
    def display_name = common_name.presence || name.presence
    def label = display_name.presence
  end

  # « Patch » est le mot du canvas ; ici c'est une FORME, sans lien avec le
  # modèle `Patch` — le nom le dit pour qu'aucune lecture ne s'y trompe.
  PatchShape = Struct.new(:name, :color, :vertices, keyword_init: true)

  # L'ordre canonique des strates à la légende : de la canopée au sol. C'est
  # l'ordre de la palette, pas l'ordre alphabétique — une légende de forêt
  # comestible se lit de haut en bas.
  STRATA_ORDER = PaletteItem::STRATA

  attr_reader :snapshot

  def initialize(snapshot)
    @snapshot = snapshot || {}
  end

  # L'index des entrées de palette du snapshot, par référence.
  def palette_by_ref
    @palette_by_ref ||= Array(snapshot["palette"]).index_by { |entry| entry["ref"] }
                                                  .transform_values { |entry| entry["attrs"] || {} }
  end

  def patches
    return [] unless snapshot["patches"]

    @patches ||= Array(snapshot["patches"]).map do |dump|
      PatchShape.new(name: dump["name"].to_s, color: dump["color"].presence || "#5b5781",
                     vertices: Array(dump["vertices"]))
    end
  end

  # TOUS les plants du plan : ceux d'un patch et les sujets isolés, dans le même
  # sac. La carte publique ne distingue pas les deux — un arbre est un arbre.
  def markers
    @markers ||= begin
      dumps = Array(snapshot["scene_markers"]) +
              Array(snapshot["patches"]).flat_map { |p| Array(p["markers"]) }
      dumps.map { |dump| build_marker(dump) }.sort_by { |m| m.number.to_i }
    end
  end

  def markers_numbered(number) = markers.select { |m| m.number.to_i == number.to_i }

  def plants_count = markers.size

  # Le nombre d'ESPÈCES distinctes du plan : ce que la palette dit, pas ce que
  # les numéros disent (deux plants du même pommier font une espèce).
  def species_count
    markers.filter_map { |m| m.name.presence&.downcase }.uniq.size
  end

  # Les strates RÉELLEMENT présentes, dans l'ordre canonique : une légende ne
  # montre pas ce qui n'est pas sur la carte.
  def strata_present
    present = markers.filter_map(&:strata).uniq
    STRATA_ORDER.select { |s| present.include?(s) }
  end

  # La fiche botanique d'une entrée de palette, lue du catalogue VIVANT.
  # Variété d'abord (elle fait foi sur le nom latin), espèce ensuite ; à défaut
  # d'identifiant, on retombe sur le nom latin du snapshot — un plan publié
  # avant que la fiche n'existe se met à jour tout seul le jour où elle arrive.
  def self.botanical_record(marker)
    variety = marker.variety_id.present? ? Plant::Variety.find_by(id: marker.variety_id) : nil
    species = variety&.species || species_by_latin(marker.name)
    [ species, variety ]
  end

  def self.species_by_latin(latin)
    return nil if latin.blank?

    Plant::Species.where("LOWER(latin_name) = ?", latin.to_s.downcase).first
  end

  private

  def build_marker(dump)
    attrs = palette_by_ref[dump["palette_item_ref"]] || {}
    Marker.new(
      number: dump["number"],
      x: dump["x"].to_f,
      y: dump["y"].to_f,
      strata: attrs["strata"].presence,
      name: attrs["name"].presence || dump["species_name"].presence,
      common_name: attrs["common_name"].presence,
      variety_id: attrs["variety_id"],
      harvest_months: Array(attrs["harvest_months"])
    )
  end
end
