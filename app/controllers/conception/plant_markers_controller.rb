module Conception
  # 7b.4-V1 T6 (ISC-499) — le placement précis : génération assistée des
  # marqueurs d'une ligne de composition (« placer les {n} »), ajustement au
  # drag (autosave JSON), retrait en bloc (corbeille spine, confirmé côté
  # client). La garde marqueur↔item inter-projets vit sur la spine (T1).
  #
  # F1 (2026-08-12) — et LES SUJETS ISOLÉS : un plant posé directement sur la
  # scène, hors de tout patch (le noyer au milieu du pré). Même modèle, même
  # écriture ; ce qui change est le parent — la scène plutôt qu'un patch — et
  # c'est ce parent qui décide de quel côté de l'addition le plant tombe
  # (`PlantedQuantities`).
  #
  # F4 (2026-08-12) — le panneau d'un plant : son numéro se saisit à la main
  # quand le terrain porte déjà une numérotation. Rare, donc jamais au premier
  # plan : on l'ouvre en double-cliquant le plant sur le plan.
  class PlantMarkersController < BaseController
    # Le panneau d'un plant (frame `cn-selection`) — F4.
    def show
      recording = design_recording!("PlantMarker", params[:id])
      render partial: "projects/conception_editors/marker_panel",
             locals: { recording: recording, duplicates: duplicate_numbers(recording),
                       concept: scene_of(recording) }, layout: false
    end

    # Deux gestes, une action : la génération assistée d'une ligne de
    # composition (patch_recording_id) et la pose d'un sujet isolé (concept_id
    # + x/y). Les deux composent des PlantMarker ; seul le parent diffère.
    def create
      return create_isolated if params[:concept_id].present?

      patch = design_recording!("Patch", params.require(:patch_recording_id))
      return unless ensure_editor!(patch.bucket_id)
      palette_item = PaletteItem.find(params.require(:palette_item_id))
      # Le calcul (ce qui manque à la ligne) et le semis vivent au modèle,
      # partagés avec l'API.
      patch.recordable.place_missing_markers!(palette_item: palette_item, creator: Current.user)
      broadcast_conception_change!(patch.bucket_id)
      redirect_to project_conception_editor_path(patch.bucket, selected: patch.id, zoom: 1), status: :see_other
    end

    # Le drag d'un marqueur enregistre en silence, comme les sommets. Le numéro,
    # lui, passe par le panneau (HTML) et revient sur la page.
    def update
      recording = design_recording!("PlantMarker", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      # #1324 — le houppier se saisit en MÈTRES (l'unité du terrain) ; la
      # conversion en centimètres entiers vit au modèle (`diameter_m=`), avec la
      # garde des 50 m — l'API polymorphe compose sans passer par ici.
      attrs = params.require(:plant_marker).permit(:x, :y, :number, :diameter_m).to_h
      attrs["number"] = nil if attrs["number"] == ""
      recording.recordable.update!(attrs)
      broadcast_conception_change!(recording.bucket_id)

      respond_to do |format|
        format.json { head :ok }
        format.html { redirect_to marker_return_path(recording), status: :see_other }
      end
    rescue ActiveRecord::RecordInvalid => e
      respond_to do |format|
        format.json { head :unprocessable_content }
        format.html do
          redirect_to marker_return_path(recording), status: :see_other, alert: refusal_message(e.record)
        end
      end
    end

    # Le retrait d'UN plant (panneau) — corbeille spine, confirmé côté client.
    def destroy
      recording = design_recording!("PlantMarker", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      design = recording.bucket
      recording.trash!
      recording.record_event!(actor: Current.user, action: "trashed")
      broadcast_conception_change!(design.id)
      redirect_to project_conception_editor_path(design), status: :see_other,
                  notice: t("conceptio.editor.marker_panel.removed")
    end

    # Retrait EN BLOC des placements d'une ligne — corbeille spine, un seul
    # geste confirmé plutôt que n suppressions à l'unité.
    def destroy_all
      patch = design_recording!("Patch", params.require(:patch_recording_id))
      return unless ensure_editor!(patch.bucket_id)
      patch.recordable.trash_line_markers!(params.require(:palette_item_id))
      broadcast_conception_change!(patch.bucket_id)
      redirect_to project_conception_editor_path(patch.bucket, selected: patch.id, zoom: 1), status: :see_other
    end

    private

    # F1 — un sujet isolé : enfant de la SCÈNE, jamais d'un patch. Il n'a pas de
    # ligne de composition (il n'y a pas de surface à laquelle rapporter une
    # densité) ; c'est le marqueur lui-même qui est la quantité, un pour un.
    def create_isolated
      concept = design_recording!("Concept", params.require(:concept_id))
      return unless ensure_editor!(concept.bucket_id)
      palette_item = PaletteItem.find(params.require(:palette_item_id))
      # #1327 — la composition elle-même vit dans `IsolatedPlantPlacement` : la
      # détection de photos pose EXACTEMENT le même objet, et deux copies
      # auraient divergé au premier ajustement de la numérotation.
      recording = IsolatedPlantPlacement.new(concept_recording: concept, palette_item: palette_item,
                                             creator: Current.user, x: params[:x], y: params[:y]).call
      broadcast_conception_change!(concept.bucket_id)
      # #1384 (ISC-1481) — le panneau du plant s'ouvre comme au retour de
      # `?marker=` : c'est son URL qui voyage, pas une navigation.
      canvas_created(recording, redirect: project_conception_editor_path(concept.bucket, marker: recording.id),
                                url: conception_plant_marker_path(recording), status: :see_other,
                                notice: t("conceptio.editor.toasts.isolated_placed", name: palette_item.display_name))
    rescue ActiveRecord::RecordInvalid
      canvas_refused(redirect: project_conception_editor_path(concept.bucket), status: :see_other,
                     alert: t("conceptio.editor.toasts.invalid_shape"))
    end


    # Le refus DIT ce qu'il refuse : deux champs au panneau, deux messages. Un
    # « numéro refusé » sur un houppier de 60 m envoie corriger le mauvais champ.
    def refusal_message(record)
      return t("conceptio.editor.marker_panel.invalid_diameter") if record.errors.include?(:diameter_cm)
      t("conceptio.editor.marker_panel.invalid_number")
    end

    # #1324 — la SCÈNE du plant : c'est elle qui porte l'échelle, et sans échelle
    # le panneau ne promet aucun houppier dessiné. Le parent d'un plant est soit
    # la scène (sujet isolé), soit son patch — dont le parent est la scène.
    def scene_of(recording)
      parent = recording.parent
      return parent.recordable if parent&.recordable_type == "Concept"
      grand = parent&.parent
      grand&.recordable if grand&.recordable_type == "Concept"
    end

    # Le panneau reste ouvert après une écriture : on vient d'y saisir un numéro,
    # on veut le voir posé sur le plan sans rouvrir quoi que ce soit.
    def marker_return_path(recording)
      project_conception_editor_path(recording.bucket, marker: recording.id)
    end

    # F4 — les AUTRES plants du même design qui portent déjà ce numéro. On
    # n'interdit pas (renuméroter un plan passe par des états transitoires :
    # échanger 12 et 13 exige de poser deux fois 12), on le DIT.
    def duplicate_numbers(recording)
      number = recording.recordable.number
      # #1051 (phase 2) — DÉFAUT LATENT, DÉCOUVERT EN OUVRANT CE PANNEAU DEPUIS
      # LE BORD « SUJET » D'ISC-931. Le repli rendait un TABLEAU vide là où les
      # autres chemins rendent un entier, et la vue fait `duplicates.positive?` :
      # ouvrir le panneau d'un plant SANS NUMÉRO levait `undefined method
      # 'positive?' for an instance of Array` — un 500. Invisible jusqu'ici parce
      # que l'éditeur numérote à la pose (`next_number_for`) ; mais
      # `PlantMarkersController#create` accepte `number: nil`, et un import n'en
      # pose aucun. Le repli rend maintenant ce que la vue attend.
      return 0 if number.blank?
      PlantMarker.joins(:recording)
                 .where(recordings: { bucket_id: recording.bucket_id, status: "active" })
                 .where(number: number).where.not(id: recording.recordable_id).count
    end
  end
end
