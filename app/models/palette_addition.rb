# 7b.4-V1 T4b (ISC-491), puis #1323 (ISC-1361) — L'AJOUT D'UN SPECIMEN À LA
# PALETTE, ÉCRIT UNE SEULE FOIS.
#
# Deux gestes mènent désormais ici, et ils doivent composer le même item :
#   • le tiroir « Ajouter une espèce ou variété » (`Conception::NurseryController`),
#     quand la fiche existe déjà au catalogue ;
#   • la modale « Créer une espèce / une variété » (`Conception::CatalogueController`),
#     quand elle n'existait pas — créer, c'est AUSSI ajouter (ISC-1361).
#
# Ce qui se joue ici et qu'une seconde implémentation perdrait au premier
# correctif : les défauts raisonnés (strate déduite du port de la plante, nom
# latin COMPLET plutôt que le cultivar nu, statut proposé), le rattachement à
# l'espèce ET à la variété (sans quoi la fiche botanique du tableur reste vide),
# la racine de l'outil palette créée au besoin, et le refus du doublon jugé sur
# le rattachement RÉEL — variété si l'on a choisi un cultivar, espèce sinon.
class PaletteAddition
  Result = Struct.new(:status, :recording, :item, keyword_init: true) do
    def added? = status == :added
    def already_there? = status == :already_there
  end

  # `species` seule, `variety` seule (son espèce est reprise), ou les deux.
  def initialize(design:, user:, species: nil, variety: nil)
    @design = design
    @user = user
    @variety = variety
    @species = variety&.species || species
    raise ArgumentError, "un ajout de palette demande une espèce ou une variété" unless @variety || @species
  end

  def call
    if (existing = existing_recording)
      return Result.new(status: :already_there, recording: existing, item: existing.recordable)
    end

    item = compose_item
    recording = Recording.compose!(bucket: @design, creator: @user, parent: palette_root,
                                   recordable: item, title: item.display_name)
    recording.record_event!(actor: @user, action: "created")
    Result.new(status: :added, recording: recording, item: item)
  end

  private

  def compose_item
    PaletteItem.new(
      variety: @variety,
      # ESPÈCE RATTACHÉE, et pas seulement son nom. Sans ce lien, un specimen
      # choisi dans le catalogue en ressortait en texte libre : fiche botanique
      # vide et « non rattaché », alors que la donnée est là.
      plant_species: @species,
      name: @variety ? @variety.full_latin_name : @species.latin_name,
      common_name: @variety&.common_names_fr.presence || @species&.common_names_fr.to_s.split(",").first&.strip,
      strata: PaletteItem.strata_for_plant_type(@species&.plant_type)
    )
  end

  # La garde anti-doublon ne portait que sur la variété : la même espèce pouvait
  # entrer deux fois dans la palette sans un mot.
  def existing_recording
    scope = @design.recordings.active.where(recordable_type: "PaletteItem")
                   .joins("JOIN palette_items pi ON pi.id = recordings.recordable_id")
    scope = if @variety
      scope.where([ "pi.variety_id = ?", @variety.id ])
    else
      scope.where([ "pi.species_id = ?", @species.id ])
    end
    scope.first
  end

  # Les items rejoignent la racine de l'outil palette du projet — la fiche
  # design (7b.1) agrège par là ; créée au besoin, comme la scène Concept.
  def palette_root
    @design.tools.find_by(kind: "palette")&.root_recording ||
      @design.install_tool!(kind: "palette", creator: @user).root_recording
  end
end
