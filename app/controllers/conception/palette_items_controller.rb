module Conception
  # 7b.4-V1 T3/T4 (ISC-489/490/494) — l'édition d'un specimen de palette :
  # statut depuis la carte de composition (T3), cellules du tableur vivant (T4).
  # Deux retours possibles : le panneau du patch (frame) quand le geste part de
  # la composition, l'onglet Palette sinon ; l'autosave JSON répond `head :ok`.
  class PaletteItemsController < BaseController
    # Les listes vivent au modèle (`PaletteItem::EDITABLE_FIELDS`,
    # `PaletteItem::BOTANICAL_KEYS`) : l'API écrit la même fiche.

    # Le tiroir « Préciser la variété » (frame + modale). Les candidats : les
    # cultivars de l'espèce du specimen d'abord — c'est le cas courant, préciser
    # `Rubus idaeus` en `'Fallgold'` —, une recherche libre du catalogue sinon
    # (un specimen en texte pur n'a pas d'espèce d'où partir).
    def variety
      @recording = design_recording!("PaletteItem", params[:id])
      @item = @recording.recordable
      @query = params[:q].to_s.strip
      @base = @item.botanical_base
      # L'état du tableur voyage AVEC le tiroir : on revient à la même vue, au
      # même filtre. `back_q` et non `q` — `q` est la recherche du catalogue ici.
      @back = { view: params[:view].presence, q: params[:back_q].presence,
                strata: (Array(params[:strata]) & PaletteItem::STRATA).presence }
      @varieties, @species = candidates_for(@item, @query)
      render partial: "projects/conception_editors/variety_picker", layout: false
    end

    def update
      recording = design_recording!("PaletteItem", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      raw = params.require(:palette_item)
      # F8 / T4 — cellules, prix, rattachement botanique et titre : une seule
      # écriture, au modèle (`PaletteItem#reviser_fiche!`), partagée avec l'API.
      recording.recordable.reviser_fiche!(
        raw.permit(*PaletteItem::EDITABLE_FIELDS, :unit_price_euros, *PaletteItem::BOTANICAL_KEYS)
      )

      respond_to do |format|
        format.json { head :ok }
        format.html { redirect_after_update(recording) }
      end
    rescue ActiveRecord::RecordInvalid
      respond_to do |format|
        format.json { head :unprocessable_content }
        format.html { redirect_after_update(recording) }
      end
    end

    # ISC-570 — RETIRER un specimen de la palette. Le geste manquait : un
    # specimen ajouté d'un clic de trop au tiroir pépinière restait pour
    # toujours, dans les cinq vues, les compteurs de strate, les exports et le
    # rail du canvas. « Écarté » ne le remplace pas — écarter, c'est dire qu'on
    # a renoncé à une plante qu'on avait envisagée ; ça reste une décision de
    # conception, pas une correction de saisie.
    #
    # On REFUSE quand il est déjà engagé (composé, placé, ou au registre de
    # suivi) — et on dit où : retirer la ligne de palette laisserait des
    # compositions et des plants pointant un specimen disparu. C'est au designer
    # de les défaire d'abord, l'outil ne tranche pas à sa place.
    def destroy
      recording = design_recording!("PaletteItem", params[:id])
      return unless ensure_editor!(recording.bucket_id)
      item = recording.recordable

      if (attaches = attachments_of(item)).any?
        redirect_back fallback_location: project_conception_editor_path(recording.bucket, tab: "palette"),
                      alert: t("conceptio.editor.palette.in_use", usages: attaches.to_sentence), status: :see_other
        return
      end

      recording.trash!
      recording.record_event!(actor: Current.user, action: "trashed")
      broadcast_conception_change!(recording.bucket_id)
      redirect_back fallback_location: project_conception_editor_path(recording.bucket, tab: "palette"),
                    notice: t("conceptio.editor.palette.removed", name: item.display_name), status: :see_other
    end

    private

    # Ce qui retient un specimen dans le projet (`PaletteItem#usages`), dit en
    # français plutôt qu'en noms de tables.
    def attachments_of(item)
      item.usages.map { |key, count| t("conceptio.editor.palette.usage_#{key}", count: count) }
    end

    def candidates_for(item, query)
      species = item.species
      if query.present?
        [ Plant::Variety.where(id: Plant::Variety.matching(query).select(:id)).preload(:species).alphabetical.limit(12).to_a,
          Plant::Species.matching(query).alphabetical.limit(6).to_a ]
      elsif species
        [ Plant::Variety.where(species_id: species.id).preload(:species).alphabetical.limit(30).to_a, [] ]
      else
        [ [], [] ]
      end
    end

    def redirect_after_update(recording)
      if params[:patch_recording_id].present?
        patch = design_recording!("Patch", params[:patch_recording_id])
        redirect_to conception_patch_path(patch), status: :see_other
      else
        design = recording.bucket
        redirect_to project_conception_editor_path(
          design, tab: "palette", view: params[:view].presence,
          q: params[:q].presence, strata: params[:strata].presence
        ), status: :see_other
      end
    end
  end
end
