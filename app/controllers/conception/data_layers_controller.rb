module Conception
  # 7b.4-V1 T8b (ISC-500) — l'ancrage géographique de la scène (centre
  # Lambert 72, saisi ou collé depuis WalOnMap) et la préparation des calques :
  # la grille MNT est récupérée UNE fois et cachée sur le Concept.
  class DataLayersController < BaseController
    def update
      concept = design_recording!("Concept", params.require(:concept_id))
      return unless ensure_editor!(concept.bucket_id)
      layers = params.require(:data_layers)
      # Deux gestes, un seul formulaire : poser l'ancrage, ou le corriger de
      # quelques mètres quand le GPS du cliché a menti (voir nudge_anchor!).
      if layers[:dx_m].present? || layers[:dy_m].present?
        concept.recordable.nudge_anchor!(dx_m: layers[:dx_m].to_f, dy_m: layers[:dy_m].to_f)
      else
        concept.recordable.anchor_and_cache_geo!(
          lambert_x: layers[:lambert_x].to_f,
          lambert_y: layers[:lambert_y].to_f
        )
      end
      broadcast_conception_change!(concept.bucket_id)
      redirect_to project_conception_editor_path(concept.bucket), notice: t("conceptio.editor.data_layers.prepared")
    rescue ActiveRecord::RecordInvalid
      redirect_to project_conception_editor_path(concept.bucket), alert: t("conceptio.editor.data_layers.needs_calibration")
    rescue ActiveRecord::RecordNotFound
      # Le filet à tout faire ci-dessous est là pour WalOnMap (réseau, format),
      # PAS pour la garde d'accès : il attrapait le 404 de `design_recording!`
      # et retombait sur `concept` — nil — en 500. Mesuré le 2026-09-03 sur un
      # porteur du grant non-membre du projet (#1067, ISC-972). Un design
      # invisible reste un 404 : c'est la seule réponse qui n'en dit rien.
      raise
    rescue StandardError => e
      Rails.logger.warn("WalOnMap: #{e.class} #{e.message}")
      redirect_to project_conception_editor_path(concept.bucket), alert: t("conceptio.editor.data_layers.fetch_failed")
    end
  end
end
