# #1327 (ISC-1396/1397) — ce dont la visionneuse a besoin pour RENDRE une
# détection, et rien de plus. Fichier à part et non une méthode de plus dans
# `ConceptioHelper` : c'est un bloc d'écran autonome, et cinq chantiers touchent
# l'outil « Conception » en même temps.
module WorksiteDetectionsHelper
  # Les marqueurs déjà posés depuis les détections de CETTE scène, en UNE
  # requête pour toute la page. Sans ça, une page de cinquante détections
  # placées aurait fait cinquante requêtes pour afficher cinquante numéros.
  #
  # Ne rend que les recordings ENCORE VIVANTS : c'est ce qui fait que « retirer
  # le plant depuis l'éditeur ne casse rien » — la détection dont le marqueur a
  # été corbeillé redevient simplement plaçable, sans qu'on ait à aller nettoyer
  # quoi que ce soit dans le JSON de la scène.
  # Bornés au BUCKET de la scène, et pas seulement à leurs identifiants : ce
  # sont des identifiants lus dans du JSON, et un `where(id: ids)` nu rendrait
  # le numéro d'un plant d'un autre chantier — donc d'un autre hub — dès qu'une
  # scène aurait été dupliquée ou son album restauré. Le scope est la garde.
  def detection_markers_for(scene)
    @detection_markers_for ||= {}
    @detection_markers_for[scene.id] ||= begin
      ids = scene.album_detections.values.flat_map { |d| Array(d["plants"]) }
                 .filter_map { |p| p["placed_marker_id"] }.uniq
      bucket_id = scene.recording&.bucket_id
      if ids.any? && bucket_id
        Recording.active.where(id: ids, bucket_id: bucket_id).preload(:recordable).index_by(&:id)
      else
        {}
      end
    end
  end

  # « sûre / probable / incertaine » — trois mots français et non « high /
  # medium / low ». C'est ce que l'humain lit avant de décider s'il confirme.
  def detection_confidence_label(confidence)
    t("conceptio.worksite.detection.confidence.#{confidence}",
      default: t("conceptio.worksite.detection.confidence.low"))
  end

  # La pastille de strate, de la même couleur que sur le plan : on reconnaît
  # une canopée d'un couvre-sol sans lire.
  # `aquatic` n'a pas de jeton (les sept strates peintes s'arrêtent à `root`) :
  # on retombe sur le gris neutre plutôt que de fabriquer une variable CSS
  # inexistante, qui rendrait la pastille TRANSPARENTE — invisible sans rien
  # signaler.
  STRATA_PEINTES = %w[canopy sub_canopy shrub herbaceous ground_cover vine root].freeze

  def detection_strata_style(strata)
    return "background-color: var(--color-loam-300)" unless STRATA_PEINTES.include?(strata.to_s)

    "background-color: var(--color-strata-#{strata.to_s.dasherize})"
  end

  # « Malus domestica (Pommier) » sans jamais rendre « () » quand un des deux
  # manque — un vide entre parenthèses se lit comme un bug.
  def detection_title(plant)
    commun = plant["common_name_fr"].to_s.strip
    latin = plant["latin_name"].to_s.strip
    return latin if commun.blank?
    return commun if latin.blank? || latin == commun

    "#{commun} (#{latin})"
  end
end
