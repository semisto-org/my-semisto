# 7b.4-V1.x T8 (ISC-529/530, D13) — l'album de chantier d'un projet design :
# les médias d'Immich, projetés sur le plan.
#
# LE CHOIX DE PROJECTION, et pourquoi il n'y a pas de géodésie ici.
# La scène est ancrée en Lambert 72 (le géoportail wallon ne parle que ça),
# Immich donne du WGS84. Convertir de l'un à l'autre demanderait un changement
# de datum dont l'erreur (~1 m au mieux) se cumulerait à celle du GPS d'un
# téléphone sous couvert arboré (5 à 10 m) — pour un résultat qu'on ne peut pas
# vérifier depuis un bureau.
#
# On projette donc en RELATIF : le centre de l'album (médiane des points GPS)
# EST le chantier, et chaque média se place par rapport à lui, en mètres, sur
# un plan tangent local. À l'échelle d'un jardin (quelques dizaines de mètres),
# cette approximation est exacte au centimètre — et elle ne suppose aucun
# datum. Le décalage d'ensemble, lui, se corrige à la main : le calque se
# déverrouille et les vignettes se déplacent (le prototype le promet).
class WorksiteAlbum
  # Un degré de latitude en mètres (constant) ; en longitude il faut le cosinus
  # de la latitude — c'est toute la « projection ».
  METERS_PER_DEG_LAT = 110_540.0
  METERS_PER_DEG_LON = 111_320.0

  # x, y : fractions de scène (0..1). `manual` : posée à la main (ISC-930), donc
  # rendue autrement — une position devinée par un téléphone et une position
  # affirmée par un humain ne valent pas la même chose et ne doivent pas se
  # ressembler.
  Pin = Data.define(:media, :x, :y, :manual) do
    def manual? = manual
  end

  attr_reader :medias, :truncated, :error

  def initialize(concept:, medias: [], truncated: false, error: nil, offset: nil, positions: nil)
    @concept = concept
    @medias = medias
    @truncated = truncated
    @error = error
    @offset = offset || {}
    @positions = positions || {}
  end

  def located = medias.select(&:located?)
  def unlocated = medias.reject(&:located?)

  # ── ISC-930 (#1051) — ce qui est posé à la main, et ce qui manque ──────────
  #
  # `unplaced` est le chiffre du tiroir : les médias qui ne sont NI géolocalisés
  # NI posés. C'est lui qu'on nomme à l'écran (« N photos sans position »),
  # parce que c'est lui qui décrit le travail restant — `unlocated` compte aussi
  # celles qu'on vient de placer, et le tiroir ne baisserait jamais.
  def manual?(media) = @positions.key?(media.id.to_s)
  def placed = medias.select { |m| manual?(m) }
  def unplaced = medias.reject { |m| manual?(m) || m.located? }

  # Ce que la visionneuse doit connaître : tout ce qui est cliquable sur cet
  # écran. Une photo posée à la main y entre — sans quoi cliquer son épingle
  # ouvrirait la PREMIÈRE photo de l'album, sans que rien ne le dise.
  def viewable = (located + placed).uniq(&:id)

  # Le centre du chantier : la MÉDIANE des points, pas la moyenne — une photo
  # prise sur la route en arrivant ne doit pas déplacer tout le jardin.
  def center
    return nil if located.empty?
    { lat: median(located.map { |m| m.latitude.to_f }), lng: median(located.map { |m| m.longitude.to_f }) }
  end

  # Les épingles, en fractions de scène : celles que le GPS calcule, puis celles
  # qu'on a posées. Sans scène calée, aucune épingle : on ne sait pas combien de
  # mètres fait l'écran (et on le dit à l'écran).
  def pins = geo_pins + manual_pins

  def geo_pins
    origin = center
    return [] if origin.nil? || !calibrated_scene?

    width = @concept.width_m.to_f
    height = @concept.height_m.to_f
    cos_lat = Math.cos(origin[:lat] * Math::PI / 180)
    located.filter_map do |media|
      next if manual?(media) # une position affirmée bat une position devinée
      dx = (media.longitude.to_f - origin[:lng]) * METERS_PER_DEG_LON * cos_lat
      dy = (origin[:lat] - media.latitude.to_f) * METERS_PER_DEG_LAT
      x = 0.5 + (dx + @offset["x"].to_f) / width
      y = 0.5 + (dy + @offset["y"].to_f) / height
      next unless x.between?(-0.05, 1.05) && y.between?(-0.05, 1.05)
      Pin.new(media: media, x: x.round(4), y: y.round(4), manual: false)
    end
  end

  # ISC-930 — les épingles posées à la main ne dépendent NI du centre de l'album
  # NI du décalage du calque : elles sont déjà dans le repère de la scène. Un
  # album sans une seule photo géolocalisée n'a pas de centre — et doit
  # pourtant montrer ce qu'on y a posé, sinon le geste ne sert à rien là où il
  # sert le plus.
  def manual_pins
    return [] unless calibrated_scene?

    placed.filter_map do |media|
      point = @positions[media.id.to_s]
      next if point.nil?
      Pin.new(media: media, x: point["x"].to_f.round(4), y: point["y"].to_f.round(4), manual: true)
    end
  end

  # Combien de médias tombent HORS de la scène : le chiffre qui dit « ton calage
  # ou ton décalage est à revoir », au lieu de les faire disparaître en silence.
  # Ne compte que la projection GPS — une photo replacée à la main a cessé
  # d'être un problème de calage.
  def out_of_frame = located.count { |m| !manual?(m) } - geo_pins.size

  def years = medias.filter_map { |m| m.taken_at&.year }.uniq.sort.reverse

  # ── ISC-932 (#1051) — LES POINTS DE VUE, ET CEUX QUI SE COMPARENT ─────────
  #
  # Le regroupement lui-même vit dans `WorksiteViewpoints` (une requête, pas une
  # boucle) ; l'album n'en garde que la lecture. Les épingles POSÉES À LA MAIN y
  # entrent au même titre que les géolocalisées : une photo replacée par un
  # humain est à sa place, et refuser qu'elle forme un point de vue serait punir
  # le geste de la phase 1.
  #
  # Mémoïsé : la page lit les points de vue trois fois (le plan, la liste, la
  # comparaison ouverte). Une requête par lecture serait trois pour rien.
  def viewpoints
    @viewpoints ||= WorksiteViewpoints.new(pins: pins, width_m: @concept&.width_m,
                                           height_m: @concept&.height_m).all
  end

  # Ce qui offre un AVANT / APRÈS : au moins deux dates. Un point de vue à une
  # seule date ne figure nulle part — il ne propose rien, plutôt qu'un curseur
  # inerte qui fait croire à une panne.
  def comparable_viewpoints = viewpoints.select(&:comparable?)

  # La comparaison que désigne une URL. `comparable?` est REVÉRIFIÉ ici et pas
  # seulement à l'affichage : une clé collée dans un rapport peut désigner un
  # point de vue qui n'a plus qu'une date (une photo retirée de l'album), et
  # rouvrir un glissement sur une seule image serait mentir.
  def viewpoint(key)
    return nil if key.blank?
    comparable_viewpoints.find { |point| point.key == key.to_s }
  end

  private

  def calibrated_scene?
    return false unless @concept&.calibrated?
    @concept.width_m.to_f.positive? && @concept.height_m.to_f.positive?
  end

  def median(values)
    sorted = values.sort
    mid = sorted.size / 2
    sorted.size.odd? ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0
  end
end
