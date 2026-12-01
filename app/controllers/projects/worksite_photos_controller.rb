module Projects
  # 7b.4-V1.x T8 (ISC-529→531, D13) — les photos de chantier : Terranova LIT
  # l'album Immich du projet et le projette sur le plan. Aucune écriture dans
  # Immich, jamais — le rail « Rafraîchir » relit, il ne synchronise pas.
  #
  # Epic #1014 (ISC-847, Phase 3) — déplacé de
  # `Conceptio::WorksitePhotosController` sous le projet : shell Projecto, garde
  # par appartenance au projet (ISC-844).
  class WorksitePhotosController < DesignBaseController
    def show
      @concept = concept_recording_for(@design)
      scene = @concept.recordable
      @client = ImmichClient.new
      @year = params[:year].presence&.to_i
      @kind = %w[IMAGE VIDEO].include?(params[:kind]) ? params[:kind] : nil

      @albums = @client.configured? && scene.album_id.nil? ? safe { @client.albums } : []
      @album = load_album(scene)
      # ISC-931 (#1051) — CE QUE MONTRENT LES PHOTOS, en DEUX requêtes pour tout
      # l'album : ce qui est déjà rattaché, et ce à quoi on peut rattacher.
      # Une requête par photo ouverte dans la visionneuse en aurait fait
      # cinquante, pour une page qui se charge une fois.
      @photo_links = WorksitePhotoLink.recordings_by_asset(@design)
      @link_subjects = link_subjects
      # ISC-932 (#1051) — LA COMPARAISON EST DANS L'URL, ET NULLE PART AILLEURS.
      #
      # C'est ce que « la comparaison se partage par une URL qui la rouvre telle
      # quelle » veut dire, pris au mot : l'état ouvert n'est pas une variable de
      # JavaScript qu'un lien devrait ensuite rejouer, c'est le paramètre qui a
      # produit la page. Coller l'URL dans un rapport client rouvre donc la même
      # chose par construction, sans code à écrire pour ça.
      #
      # `@viewpoint_missing` dit la seule chose qu'un lien mort a le droit de
      # faire : l'avouer. Un album dont on a retiré une photo peut laisser un
      # point de vue avec une seule date ; la page s'ouvre quand même, et dit
      # pourquoi elle ne montre pas ce qu'on venait voir.
      @viewpoint = @album.viewpoint(params[:viewpoint])
      @viewpoint_missing = params[:viewpoint].present? && @viewpoint.nil?
      # #1327 (ISC-1397/1398/1399) — trois chiffres pour toute la page, calculés
      # UNE fois. `@placeable_assets` est l'ensemble des photos qui ont une place
      # sur le plan (GPS projeté ou position posée à la main) : c'est la réponse
      # à « peut-on poser un plant depuis cette photo ? », et la recalculer par
      # photo aurait reprojeté l'album quarante fois pour la même page.
      @placeable_assets = @album.pins.map { |pin| pin.media.id }.to_set
      @undetected_count = @album.medias.count { |m| m.kind != "VIDEO" && scene.album_detection_for(m.id).blank? }
      @detection_cost_eur = detection_cost_eur
    end

    # Rattacher un album à la scène : un geste, une fois. Le détacher aussi.
    def update
      return unless ensure_editor!(@design.id)
      scene = concept_recording_for(@design).recordable

      if params[:album_id].present?
        client = ImmichClient.new
        album = safe { client.album(params[:album_id]) }
        scene.link_album!(id: album[:id], name: album[:name]) if album
      elsif params[:detach].present?
        scene.unlink_album!
      elsif params[:place_asset_id].present?
        # ISC-930 (#1051) — une photo sans coordonnées reçoit sa position À LA
        # MAIN. Elle est écrite sur la SCÈNE, clée par l'identifiant Immich —
        # rien ne part vers Immich, et une photo relue au « Rafraîchir »
        # retrouve sa position parce que sa clé, elle, n'a pas changé.
        scene.place_media!(asset_id: params[:place_asset_id], x: params[:x], y: params[:y])
      elsif params[:unplace_asset_id].present?
        scene.unplace_media!(asset_id: params[:unplace_asset_id])
      elsif params[:dx_m].present?
        # Le calque déverrouillé se repositionne EN MÈTRES : c'est la seule
        # correction offerte, et elle est explicite.
        scene.shift_album!(dx_m: params[:dx_m], dy_m: params[:dy_m])
      else
        scene.touch_album_sync!
      end

      redirect_to project_worksite_photos_path(@design), status: :see_other
    end

    # Relais de miniature — voir le commentaire du client : le navigateur ne peut
    # pas s'authentifier auprès d'Immich, et la clé n'a rien à faire dans une URL.
    def thumbnail
      scene = concept_recording_for(@design).recordable
      raise ActiveRecord::RecordNotFound unless scene.album_id

      client = ImmichClient.new
      image = client.thumbnail(params[:asset_id])
      raise ActiveRecord::RecordNotFound if image.nil?

      # 15 minutes de cache privé : une miniature ne change pas, et on ne veut
      # pas re-frapper Immich à chaque défilement de la liste.
      expires_in 15.minutes, public: false
      send_data image[:body], type: image[:content_type], disposition: "inline"
    rescue ImmichClient::Error
      head :bad_gateway
    end

    # ISC-928 (#1050) — relais d'octets d'une VIDÉO, par tranches bornées.
    #
    # La visionneuse n'avait qu'une cible `<img>` : une vidéo s'y ouvrait sur son
    # image fixe et ne se lisait jamais, sans que rien ne le dise. Le relais est
    # celui de la miniature (la clé reste au serveur), mais BORNÉ — cf.
    # `ImmichClient#video_chunk` : on ne met pas un film en mémoire.
    #
    # `Accept-Ranges: bytes` est ce qui autorise le navigateur à redemander la
    # suite et à déplacer le curseur ; sans lui, un 206 ne sert à rien.
    def video
      scene = concept_recording_for(@design).recordable
      raise ActiveRecord::RecordNotFound unless scene.album_id

      chunk = ImmichClient.new.video_chunk(params[:asset_id], range: request.headers["Range"])
      return head :bad_gateway if chunk.nil?

      response.headers["Accept-Ranges"] = "bytes"
      response.headers["Content-Range"] = chunk.content_range if chunk.content_range
      send_data chunk.body, type: chunk.content_type, disposition: "inline", status: chunk.status
    rescue ImmichClient::Error
      head :bad_gateway
    end

    private

    def concept_recording_for(design)
      conception_recording(design) || raise(ActiveRecord::RecordNotFound)
    end

    # ISC-1399 — CE QUE COÛTE UNE PHOTO, en euros, à l'écran. La MESURE d'abord
    # (la moyenne des vingt derniers appels réellement facturés dans ce hub),
    # l'estimation tarifaire seulement quand on n'a encore rien mesuré. Un
    # chiffre calculé depuis un barème est une promesse ; un chiffre calculé
    # depuis des factures est un fait, et c'est celui-là qu'on montre dès qu'on
    # l'a.
    def detection_cost_eur
      mesures = NovaUsageEvent.in_hub(@design.hub).where(task: PlantDetection::TASK)
                              .order(created_at: :desc).limit(20).pluck(:cost_usd)
      usd = mesures.any? ? mesures.sum.to_f / mesures.size : NovaPricing.plant_detection_estimate_usd
      NovaPricing.eur(usd)
    end

    # ISC-931 — CE À QUOI UNE PHOTO PEUT SE RATTACHER : les plants et les
    # éléments de calque ACTIFS de CE projet. Le scope est la preuve de deux
    # invariants d'un coup — pas de fuite vers un autre chantier (`@design`
    # borne le `bucket_id`) et pas de lien mort (`active` écarte ce qui est à la
    # corbeille, qui ne doit donc même pas être proposé).
    #
    # Rendu groupé par nature, dans l'ordre du plan : un designer cherche « le
    # pommier » parmi ses plants, pas dans une liste de quarante entrées mêlées.
    def link_subjects
      @design.recordings.active
             .where(recordable_type: WorksitePhotoLink::SUBJECT_TYPES)
             .preload(:recordable)
             .sort_by { |r| [ WorksitePhotoLink::SUBJECT_TYPES.index(r.recordable_type), WorksitePhotoLink.label_for(r) ] }
             .group_by(&:recordable_type)
    end

    def load_album(scene)
      return WorksiteAlbum.new(concept: scene) unless @client.configured? && scene.album_id

      medias, truncated = @client.album_media(scene.album_id)
      medias = medias.select { |m| m.taken_at&.year == @year } if @year
      medias = medias.select { |m| m.kind == @kind } if @kind
      WorksiteAlbum.new(concept: scene, medias: medias, truncated: truncated,
                        offset: scene.album_offset, positions: scene.album_positions)
    rescue ImmichClient::Error => e
      # Immich injoignable : on le DIT, on ne rend pas un album vide (qui
      # ressemblerait à « aucune photo » et ferait douter de son propre travail).
      WorksiteAlbum.new(concept: scene, error: e.message)
    end

    def safe
      yield
    rescue ImmichClient::Error
      nil
    end
  end
end
