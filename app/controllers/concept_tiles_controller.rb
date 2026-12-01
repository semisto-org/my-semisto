# #709 — les tuiles du fond de plan. Endpoint WEB interne, volontairement hors
# de `/api/v1` : ce n'est pas une ressource du domaine, c'est le transport d'un
# rendu (une tuile n'existe que pour un canvas ouvert).
#
# La garde d'accès est celle de `concepts#show`, mot pour mot : `require_hub`
# puis `visible_recording!`. Un utilisateur d'un autre hub reçoit un 404 — la
# pyramide d'une ortho de 15 ha ne fuit pas plus que le concept qui la porte. Le
# fond, lui, est cherché DANS la scène ainsi résolue (`concept.backgrounds`) :
# un identifiant forgé ne peut donc jamais désigner le fond d'un autre hub.
#
# #1325 (ISC-1372) — LA SCÈNE PORTE PLUSIEURS FONDS, chacun sa pyramide. L'URL
# les distingue (`/concepts/:id/backgrounds/:background_id/tiles/…`) ; l'ancienne
# forme sans fond reste servie et rend les tuiles du fond PAR DÉFAUT, pour qu'un
# canvas ouvert avant le déploiement ne se retrouve pas sans tuiles.
class ConceptTilesController < ApplicationController
  before_action :require_hub

  # Un an, immuable : une tuile est le contenu d'un blob figé, elle ne change
  # jamais. `private` parce que la garde d'accès est par utilisateur — aucun
  # cache partagé ne doit la ranger. Le renouvellement passe par l'URL, qui
  # porte l'identifiant du blob de pyramide.
  CACHE_CONTROL = "private, max-age=31536000, immutable".freeze

  INDEX = /\A\d+\z/

  def show
    background = load_background
    return head :not_found unless background&.tiled?
    # Les indices sont validés ici plutôt que par une contrainte de route (voir
    # le commentaire dans `config/routes.rb`) : `"x".to_i` vaut 0, et servir la
    # tuile 0/0/0 pour une URL absurde masquerait un bug d'appelant.
    return head :not_found unless [ params[:level], params[:tx], params[:ty] ].all? { |i| i.to_s.match?(INDEX) }

    bytes = BackgroundPyramid.tile(
      background.pyramid.blob,
      level: params[:level].to_i, tx: params[:tx].to_i, ty: params[:ty].to_i,
      tile_size: background.tiles["tile_size"].to_i.nonzero? || BackgroundPyramid::TILE_SIZE
    )
    return head :not_found if bytes.nil?

    response.headers["Cache-Control"] = CACHE_CONTROL
    send_data bytes, type: "image/webp", disposition: "inline"
  rescue Vips::Error, Errno::ENOENT, ActiveStorage::FileNotFoundError => e
    # Un fichier absent du disque, une pyramide corrompue : c'est une tuile
    # manquante, pas une panne. L'éditeur garde le fond `display` dessous et
    # continue de fonctionner — 404, jamais 500, et jamais d'écran vide.
    Rails.logger.warn("[ConceptTiles] tuile indisponible : #{e.class} #{e.message}")
    head :not_found
  end

  # Le repli de D8 : la file n'a pas été consommée, l'utilisateur demande la
  # génération lui-même. On rend la main IMMÉDIATEMENT — la génération part
  # dans un thread détaché (voir `BackgroundPyramidJob.start_detached`).
  def create
    background = load_background
    unless background&.tiling_worthwhile?
      return redirect_back(fallback_location: concept_path(params[:concept_id]),
                           alert: t("flash.concepts.tiles_not_applicable"))
    end

    background.update!(tiles: background.tiles.merge(
      "state" => "pending", "source_blob_id" => background.image.blob.id,
      "enqueued_at" => Time.current.iso8601
    ))
    BackgroundPyramidJob.start_detached(background.id)
    redirect_back fallback_location: concept_path(params[:concept_id]),
                  notice: t("flash.concepts.tiles_started")
  end

  private

  def load_concept = visible_recording!("Concept", params[:concept_id]).recordable

  # Le fond demandé, cherché DANS la scène — jamais par `ConceptBackground.find`,
  # qui ouvrirait les fonds de tous les hubs à qui devine un identifiant.
  def load_background
    concept = load_concept
    id = params[:background_id]
    id.present? ? concept.backgrounds.find_by(id: id) : concept.default_background
  end
end
