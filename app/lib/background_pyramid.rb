require "vips"

# #709 — la lecture d'une pyramide de tuiles. Le pendant de
# `BackgroundPyramidJob`, qui l'écrit.
#
# Tout l'intérêt du TIFF pyramidal tuilé est ici : ouvrir la page L d'un fichier
# de 15 ha et en cropper 256×256 ne lit QUE les tuiles TIFF concernées — la
# mémoire du serveur ne dépend pas du poids de l'ortho.
module BackgroundPyramid
  TILE_SIZE = 256
  QUALITY = 80

  # Un chemin local sur le disque, sans copie : le service ActiveStorage est
  # `:local` (Disk) en développement ET en production. Le repli `blob.open`
  # couvre un service distant, au prix d'un téléchargement complet.
  def self.with_local_path(blob)
    service = blob.service
    if service.respond_to?(:path_for) && File.exist?(service.path_for(blob.key))
      yield service.path_for(blob.key)
    else
      blob.open { |file| yield file.path }
    end
  end

  # La tuile (level, tx, ty) en webp, ou nil si elle est hors des bornes réelles
  # du fichier. On relit les dimensions DEPUIS la page demandée plutôt que de
  # les recalculer : vips divise par deux en arrondissant vers le BAS à chaque
  # niveau, et une borne calculée qui diverge d'un pixel du fichier produirait
  # un crop invalide — donc un 500 sur une requête de tuile.
  def self.tile(blob, level:, tx:, ty:, tile_size: TILE_SIZE)
    with_local_path(blob) do |path|
      pages = Vips::Image.new_from_file(path).get("n-pages").to_i
      return nil unless level.between?(0, pages - 1)

      page = Vips::Image.new_from_file(path, page: level)
      x = tx * tile_size
      y = ty * tile_size
      return nil if x >= page.width || y >= page.height

      width = [ tile_size, page.width - x ].min
      height = [ tile_size, page.height - y ].min
      page.crop(x, y, width, height).webpsave_buffer(Q: QUALITY)
    end
  end
end
