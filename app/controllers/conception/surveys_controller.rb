module Conception
  # #752 — LE DÉPÔT D'UN ARPENTAGE. Le navigateur a marché, accumulé ses points
  # GPS bruts et dessiné en direct ; il les rend ici EN WGS84, et c'est le
  # serveur qui projette (`Lambert72` → ancrage) puis compose le calque.
  #
  # Un contrôleur à lui, et pas une variante de `SketchLayersController` : le
  # geste n'est pas « écrire des traits », c'est « convertir une trace ». La
  # sortie, elle, est un `SketchLayer` ordinaire — genre `track` — parce qu'un
  # tracé DOIT hériter du panneau des calques, de l'œil, du renommage, de la
  # gomme et de la corbeille. Pas d'architecture parallèle pour un objet qui est
  # déjà un croquis.
  #
  # Même garde que les autres gestes du canvas (ISC-970, #1067) : le design se
  # résout par paramètre et se prouve sur le PROJET, jamais sur le grant.
  class SurveysController < BaseController
    def create
      concept_recording = design_recording!("Concept", params.require(:concept_id))
      return unless ensure_editor!(concept_recording.bucket_id)
      concept = concept_recording.recordable

      # Sans ancrage, un point GPS ne sait pas où se poser : le bouton n'est pas
      # censé exister, mais une requête à la main ne doit pas créer de calque.
      return refuse(t("conceptio.editor.survey.not_anchored")) unless concept.geo_anchored?

      track = SurveyTrack.build(concept: concept, points: raw_points)
      return refuse(t("conceptio.editor.survey.too_short", count: SurveyTrack::MIN_POINTS)) if track.nil?

      layer = SketchLayer.new(name: default_name, kind: "track", strokes: track.strokes)
      recording = Recording.compose!(
        bucket: concept_recording.bucket, creator: Current.user, parent: concept_recording,
        recordable: layer, title: layer.display_label
      )
      recording.record_event!(actor: Current.user, action: "created")
      broadcast_conception_change!(concept_recording.bucket_id)
      render json: { id: recording.id, name: layer.name, points: track.kept,
                     dropped: track.dropped, length_m: track.length_m }, status: :created
    end

    private

    def refuse(message) = render(json: { error: message }, status: :unprocessable_content)

    def default_name
      t("conceptio.editor.survey.default_name",
        date: l(Time.current.to_date), time: l(Time.current, format: :survey))
    end

    # Le corps JSON arrive en `ActionController::Parameters` imbriqués ; le
    # modèle fait sa police sur des Hash bruts, comme pour les traits du crayon.
    def raw_points
      Array(params[:points]).map { |p| p.respond_to?(:to_unsafe_h) ? p.to_unsafe_h : p }
    end
  end
end
