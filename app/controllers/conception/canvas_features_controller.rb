module Conception
  # 7b.4-V1 T2 — pose des éléments de calque WASPA (eau, accès, structure,
  # faune) depuis le canvas. La règle de géométrie par nature vit au modèle.
  #
  # F2 (2026-08-12) — et leur DESCRIPTION : un élément posé s'ouvre dans le
  # panneau de sélection, se nomme, se commente et se retire. La pose ouvre
  # elle-même le panneau : le geste « je pose un point de faune » n'est pas fini
  # tant qu'on n'a pas dit ce qu'on y a vu.
  class CanvasFeaturesController < BaseController
    def show
      @recording = design_recording!("CanvasFeature", params[:id])
      render partial: "projects/conception_editors/feature_panel", locals: { recording: @recording }, layout: false
    end

    def create
      concept = design_recording!("Concept", params.require(:concept_id))
      return unless ensure_editor!(concept.bucket_id)
      feature = CanvasFeature.new(
        kind: params.require(:canvas_feature)[:kind],
        geometry: { "points" => points_param }
      )
      recording = Recording.compose!(
        bucket: concept.bucket, creator: Current.user, parent: concept,
        recordable: feature, title: feature.display_label
      )
      recording.record_event!(actor: Current.user, action: "created")
      broadcast_conception_change!(concept.bucket_id)
      # #1384 (ISC-1482) — en JSON, le client ouvre lui-même le panneau de
      # l'élément posé, comme le faisait `?feature=` au retour.
      canvas_created(recording, redirect: project_conception_editor_path(concept.bucket, feature: recording.id),
                                url: conception_canvas_feature_path(recording),
                                notice: t("conceptio.editor.toasts.feature_created.#{feature.kind}"))
    rescue ActiveRecord::RecordInvalid
      canvas_refused(redirect: project_conception_editor_path(concept.bucket),
                     alert: t("conceptio.editor.toasts.invalid_shape"))
    end

    def update
      recording = design_recording!("CanvasFeature", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      feature = recording.recordable
      feature.update!(params.require(:canvas_feature).permit(:name, :notes).to_h)
      # Le titre du recording porte l'élément partout ailleurs (recherche,
      # activité, corbeille) : le libellé le suit, sinon « Faune » reste
      # « Faune » dans toute l'app alors que le plan dit « Blaireaux ».
      recording.update!(title: feature.display_label)
      broadcast_conception_change!(recording.bucket_id)
      render partial: "projects/conception_editors/feature_panel", locals: { recording: recording }, layout: false
    rescue ActiveRecord::RecordInvalid
      render partial: "projects/conception_editors/feature_panel",
             locals: { recording: recording }, layout: false, status: :unprocessable_content
    end

    # Retrait = corbeille spine (récupérable, tracée), confirmé côté client —
    # toute suppression exige une confirmation.
    def destroy
      recording = design_recording!("CanvasFeature", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      design = recording.bucket
      recording.trash!
      recording.record_event!(actor: Current.user, action: "trashed")
      broadcast_conception_change!(design.id)
      redirect_to project_conception_editor_path(design), status: :see_other,
                  notice: t("conceptio.editor.feature_panel.removed", name: recording.recordable.display_label)
    end

    private

    def points_param
      raw = params.require(:canvas_feature)[:points]
      raw = JSON.parse(raw) if raw.is_a?(String)
      Array(raw).map { |p| [ p[0].to_f, p[1].to_f ] }
    end
  end
end
