require "vips"
require "tempfile"

# #709 — la pyramide de tuiles d'un fond de plan trop grand pour tenir dans une
# variante (voir `ConceptBackground#tiling_worthwhile?`). Un seul TIFF
# pyramidal tuilé (tuiles 256, JPEG Q80 interne), attaché en propre : libvips
# fait de l'accès aléatoire dessus, donc `ConceptTilesController` peut cropper
# une tuile sans jamais décoder l'ortho entière.
#
# ruby-vips UNIQUEMENT, jamais de shell (D3) : le Dockerfile installe `libvips`
# (la bibliothèque) mais PAS `libvips-tools` — le binaire `vips` n'existe pas en
# production, ImageMagick non plus.
class BackgroundPyramidJob < ApplicationJob
  queue_as :default

  TILE_SIZE = BackgroundPyramid::TILE_SIZE
  QUALITY = BackgroundPyramid::QUALITY

  discard_on ActiveRecord::RecordNotFound

  # Trois essais (erreurs transitoires de stockage), puis on l'ÉCRIT : un état
  # `failed` fait retomber l'éditeur sur le comportement d'avant les tuiles,
  # au lieu de le laisser croire à une préparation éternelle.
  retry_on StandardError, attempts: 3 do |job, error|
    background = ConceptBackground.find_by(id: job.arguments.first)
    Rails.logger.error("[BackgroundPyramidJob] ConceptBackground##{job.arguments.first} abandon : #{error.class} #{error.message}")
    background&.update!(tiles: background.tiles.merge(
      "state" => "failed", "failed_at" => Time.current.iso8601, "error" => error.class.name
    ))
  end

  # Le repli quand AUCUN worker ne consomme la file (D8). `config/puma.rb` ne
  # lance le superviseur Solid Queue que si `SOLID_QUEUE_IN_PUMA` est posé, et
  # cette variable n'est définie nulle part dans le dépôt : une feature dont
  # l'activation dépend entièrement d'un job de fond ne peut pas parier dessus.
  #
  # On exécute donc dans un THREAD DÉTACHÉ, pas dans la requête : sur une ortho
  # de 72 Mo la génération se compte en minutes, très au-delà du délai du
  # proxy. La requête rend la main tout de suite, l'écran dit « préparation en
  # cours », un rechargement ramasse le résultat.
  #
  # Limites assumées, consignées dans la PR : un redéploiement pendant la
  # génération tue le thread — l'état reste `pending`, redevient « en panne »
  # après STALE_PENDING_AFTER, et l'écran repropose l'action. Idem si une
  # erreur transitoire déclenche un retry : le job réenfilé n'est consommé par
  # personne, et le même cycle se referme proprement.
  def self.start_detached(background_id)
    Thread.new do
      Rails.application.executor.wrap { perform_now(background_id) }
    rescue StandardError => e
      Rails.logger.error("[BackgroundPyramidJob] thread détaché ConceptBackground##{background_id} : #{e.class} #{e.message}")
    end
  end

  def perform(background_id)
    background = ConceptBackground.find(background_id) # discard si le fond a disparu
    return unless background.tiling_worthwhile?

    # L'image au moment où l'on commence. Une ortho de 72 Mo se tuile en
    # minutes : l'image peut être remplacée pendant ce temps, et écrire alors un
    # état `ready` produirait des tuiles périmées servies pour une autre image.
    source_blob = background.image.blob

    Vips.concurrency_set(2) # un job de fond ne prend pas toute la machine

    tempfile = Tempfile.new([ "pyramid", ".tif" ], binmode: true)
    begin
      geometry = BackgroundPyramid.with_local_path(source_blob) { |path| build_pyramid(path, tempfile.path) }

      # L'image a-t-elle changé sous nous ? Si oui, un autre job est déjà enfilé
      # pour la nouvelle : on s'efface sans rien écrire.
      background.reload
      return unless background.image.attached? && background.image.blob.id == source_blob.id

      background.pyramid.attach(
        io: File.open(tempfile.path, "rb"),
        filename: "#{source_blob.filename.base}-pyramid.tif",
        content_type: "image/tiff"
      )
      background.update!(tiles: background.tiles.merge(
        geometry.merge("state" => "ready", "source_blob_id" => source_blob.id,
                       "pyramid_blob_id" => background.pyramid.blob.id,
                       "generated_at" => Time.current.iso8601)
      ))
    ensure
      tempfile.close
      tempfile.unlink
    end
  end

  private

  # Renvoie la géométrie RELUE du fichier produit — jamais celle qu'on croyait
  # écrire. `autorot` peut échanger largeur et hauteur, et c'est cette
  # géométrie-là que la vue et l'endpoint utiliseront.
  def build_pyramid(source_path, destination_path)
    image = Vips::Image.new_from_file(source_path, access: :sequential)

    # Les variantes passent par image_processing, qui auto-rotate d'après
    # l'EXIF. La pyramide doit faire pareil, sinon elle serait tournée de 90°
    # contre le `display` posé dessous.
    image = image.autorot

    # JPEG-dans-TIFF ne porte pas d'alpha : sans aplatissement, vips refuserait
    # ou produirait des couleurs fausses. Les orthos JPEG n'ont pas d'alpha —
    # c'est la garde des PNG et TIFF déposés à la main.
    image = image.flatten(background: [ 255, 255, 255 ]) if image.has_alpha?

    image.tiffsave(destination_path, tile: true, pyramid: true, compression: :jpeg,
                   Q: QUALITY, tile_width: TILE_SIZE, tile_height: TILE_SIZE)

    produced = Vips::Image.new_from_file(destination_path)
    page_zero = Vips::Image.new_from_file(destination_path, page: 0)
    { "width" => page_zero.width, "height" => page_zero.height,
      "tile_size" => TILE_SIZE, "levels" => produced.get("n-pages").to_i }
  end
end
