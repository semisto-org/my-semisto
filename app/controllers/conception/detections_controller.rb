module Conception
  # ── #1327 (ISC-1396→1398) — LES TROIS GESTES DE LA DÉTECTION ──────────────
  #
  #   `create` — « Détecter les espèces sur cette photo ». Une photo, un appel,
  #              une liste rendue en `turbo_stream` DANS la visionneuse ouverte.
  #   `place`  — « Placer sur le plan ». Compose le plant ET le rattachement
  #              photo↔plant, en une transaction. C'est le seul geste qui écrit
  #              sur le plan, et c'est un humain qui le déclenche.
  #   `batch`  — « Détecter sur toutes les photos non analysées ». Enfile un job
  #              borné, sous verrou de scène.
  #
  # POURQUOI `create` EST SYNCHRONE ALORS QU'UN LOT EST UN JOB. Parce que
  # l'attente fait partie du geste : on clique en regardant la photo, et la
  # liste doit arriver sous les yeux, dans la visionneuse restée ouverte. Un job
  # aurait demandé un canal, un identifiant de suivi et un état vide à peindre —
  # pour une attente de quelques secondes qu'un `data-turbo-submits-with` rend
  # déjà lisible. Le lot, lui, est cinquante appels : il ne peut pas tenir dans
  # une requête, et il ne le fait pas.
  #
  # LA GARDE : éditeur du design, pas seulement membre. Un appel de modèle est
  # une DÉPENSE — c'est la même frontière que pour toute écriture de conception.
  class DetectionsController < BaseController
    # Une photo analysée. Le stream remplace le bloc de CETTE photo, rien
    # d'autre : la visionneuse ne se ferme pas et ne perd pas la photo courante.
    def create
      concept = design_recording!("Concept", params.require(:concept_id))
      return unless ensure_editor!(concept.bucket_id)

      @design = concept.bucket
      @scene = concept.recordable
      @concept_recording = concept
      @asset_id = params.require(:asset_id).to_s
      media = media_for(@scene, @asset_id)

      if media.nil?
        @error = t("conceptio.worksite.detection.error_photo")
      else
        begin
          @detection = PlantDetection.run(media: media, concept: @scene, actor: Current.user)
        rescue PlantDetection::Error => e
          # Règle #840 : la cause technique va aux journaux, l'écran reçoit une
          # phrase en français qui dit quoi faire. Et rien n'est persisté — une
          # détection ratée ne doit pas se lire demain comme « aucune plante ».
          Rails.logger.warn("[Detections] #{e.class} #{e.message}")
          @error = t("conceptio.worksite.detection.error_model")
        end
      end

      @detection ||= @scene.album_detection_for(@asset_id)
      render turbo_stream: turbo_stream.replace("viewer-detections-#{@asset_id}", partial: "projects/worksite_photos/detections",
                                                locals: detection_locals(hidden: false))
    end

    # « Placer sur le plan » — le plant ET le lien photo, ou ni l'un ni l'autre.
    def place
      concept = design_recording!("Concept", params.require(:concept_id))
      return unless ensure_editor!(concept.bucket_id)

      design = concept.bucket
      scene = concept.recordable
      asset_id = params.require(:asset_id).to_s
      index = params.require(:index).to_i
      plant = Array(scene.album_detection_for(asset_id)&.dig("plants"))[index]
      item = plant && palette_item_of(design, plant["palette_item_id"])
      point = point_for(scene, asset_id, deja_posees(scene, asset_id))

      return refuser(design, "conceptio.worksite.detection.place_impossible") if plant.nil? || item.nil? || point.nil?
      return refuser(design, "conceptio.worksite.detection.already_placed") if plant["placed_marker_id"].present?

      marker = nil
      ActiveRecord::Base.transaction do
        marker = IsolatedPlantPlacement.new(concept_recording: concept, palette_item: item,
                                            creator: Current.user, x: point[:x], y: point[:y],
                                            action: "placed_from_photo").call
        # Le rattachement photo↔plant : la photo apparaît sur la fiche du plant,
        # exactement comme un lien posé à la main (ISC-931). C'est ce qui fait
        # qu'on retrouve d'où vient ce plant six mois plus tard.
        link = WorksitePhotoLink.new(asset_id: asset_id, subject_recording: marker)
        Recording.compose!(bucket: design, creator: Current.user, parent: concept,
                           recordable: link, title: link.recording_title)
        scene.mark_detection_placed!(asset_id: asset_id, index: index, marker_recording_id: marker.id)
      end
      broadcast_conception_change!(design.id)

      redirect_to project_worksite_photos_path(design), status: :see_other,
                  notice: t("conceptio.worksite.detection.placed_notice",
                            name: item.display_name, number: marker.recordable.number)
    end

    # Le lot : borné, séquentiel, et sous verrou — deux clics ne font pas cent
    # appels facturés.
    def batch
      concept = design_recording!("Concept", params.require(:concept_id))
      return unless ensure_editor!(concept.bucket_id)

      design = concept.bucket
      scene = concept.recordable
      already_in_progress = false
      scene.with_lock do
        if scene.detections_batch_running?
          already_in_progress = true
        else
          job = PlantDetectionBatchJob.new(concept_recording_id: concept.id, actor_id: Current.user.id)
          scene.start_detections_batch!(job_id: job.job_id)
          job.enqueue
        end
      end

      key = already_in_progress ? "conceptio.worksite.detection.batch_already" : "conceptio.worksite.detection.batch_started"
      redirect_to project_worksite_photos_path(design), status: :see_other, notice: t(key)
    end

    private

    # ── L'ISOLEMENT SE REVÉRIFIE ICI, PAS SEULEMENT À LA DÉTECTION ───────────
    #
    # Une détection persistée est du JSON sur la scène, et `PlantDetection` a
    # déjà écarté tout identifiant hors palette au moment où il l'a écrite. Ce
    # n'en est pas moins le JSON qui décide, ici, de quel `PaletteItem` on
    # recopie le nom dans un `PlantMarker` — et un `PaletteItem.find_by(id:)`
    # nu suivrait n'importe quel identifiant, y compris celui d'un autre hub
    # (album restauré, scène dupliquée, JSON édité à la main). Le nom de l'item
    # entrerait alors dans ce chantier-ci par `species_name`, ce qui est
    # exactement la fuite inter-hubs que l'architecture interdit.
    #
    # On résout donc l'item PAR LE DESIGN, comme un scope et non comme un
    # filtre : appartenir à la palette de CE projet est la condition, pas une
    # coïncidence vérifiée après coup.
    def palette_item_of(design, id)
      return nil if id.blank?

      design.recordings.active
            .where(recordable_type: "PaletteItem", recordable_id: id)
            .first&.recordable
    end

    def detection_locals(hidden:)
      { design: @design, concept_recording: @concept_recording, scene: @scene,
        asset_id: @asset_id, detection: @detection, error: @error, hidden: hidden,
        placeable: placeable?(@scene, @asset_id) }
    end

    # L'album de la scène, LU UNE FOIS PAR REQUÊTE. Trois questions le
    # consultent (« ce média existe-t-il ? », « est-il plaçable ? », « à quel
    # point du plan ? ») ; sans mémoïsation, un seul clic sur « Placer »
    # rapportait trois fois les 297 médias de l'album.
    def album_of(scene)
      return @album_of if defined?(@album_of)

      @album_of = begin
        client = ImmichClient.new
        if scene.album_id.blank? || !client.configured?
          nil
        else
          media, = client.album_media(scene.album_id)
          WorksiteAlbum.new(concept: scene, medias: media, offset: scene.album_offset,
                            positions: scene.album_positions)
        end
      rescue ImmichClient::Error
        nil
      end
    end

    # Le média d'un identifiant Immich. On relit l'album plutôt que de faire
    # confiance à ce que le navigateur envoie : c'est la seule façon de savoir
    # que cette photo appartient bien à l'album de CETTE scène. Et jamais une
    # vidéo — le périmètre s'arrête aux photos, c'est écrit dans l'issue.
    def media_for(scene, asset_id)
      album_of(scene)&.medias&.find { |m| m.id == asset_id && m.kind != "VIDEO" }
    end

    # ── LA POSITION ESTIMÉE (ISC-1397) ───────────────────────────────────────
    #
    # Dans l'ordre : la position posée à la main (un humain l'a affirmée, elle
    # bat tout le reste), puis la projection GPS de l'album. Ni l'une ni
    # l'autre → pas de bouton, et l'écran dit pourquoi.
    #
    # PAS DE CAP DE PRISE DE VUE, et c'est écrit plutôt que contourné : Immich
    # n'expose pas `GPSImgDirection` dans `exifInfo` (vérifié, cf. le contrat en
    # tête d'`ImmichClient`). Sans cap, la position d'une plante DANS le cadre
    # ne se projette pas au sol. On pose donc au point de la photo — et le
    # marqueur reste déplaçable, ce qui est exactement ce que Michael a tranché
    # le 2026-09-19 : « ça suffit, le marqueur reste déplaçable ».
    def point_for(scene, asset_id, already_set = 0)
      base = scene.album_position_for(asset_id) || pin_gps(scene, asset_id)
      return nil if base.nil?

      ecarter(scene, base["x"].to_f, base["y"].to_f, already_set)
    end

    def pin_gps(scene, asset_id)
      pin = album_of(scene)&.pins&.find { |p| p.media.id == asset_id }
      pin && { "x" => pin.x, "y" => pin.y }
    end

    # L'ÉVENTAIL. Le premier plant se pose AU point de la photo ; les suivants
    # s'écartent de 0,5 m sur un cercle, pour qu'on les voie tous les deux. Les
    # empiler au même pixel aurait donné un plan où le second plant n'existe
    # visuellement pas — et personne n'irait le chercher.
    ECART_M = 0.5
    PAS_ANGULAIRE = Math::PI / 3

    def ecarter(scene, x, y, rank)
      return { x: x, y: y } if rank.zero?

      width = scene.width_m.to_f
      height = scene.height_m.to_f
      return { x: x, y: y } unless width.positive? && height.positive?

      angle = (rank - 1) * PAS_ANGULAIRE
      { x: x + (ECART_M * Math.cos(angle) / width), y: y + (ECART_M * Math.sin(angle) / height) }
    end

    def deja_posees(scene, asset_id)
      Array(scene.album_detection_for(asset_id)&.dig("plants")).count { |p| p["placed_marker_id"].present? }
    end

    def placeable?(scene, asset_id)
      scene.album_position_for(asset_id).present? || pin_gps(scene, asset_id).present?
    end

    def refuser(design, key)
      redirect_to project_worksite_photos_path(design), status: :see_other, alert: t(key)
    end
  end
end
