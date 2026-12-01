module Projects
  # 7b.4-V1.x T3 (ISC-520) — les lignes d'un devis : ajout, édition en place
  # (autosave), retrait à la corbeille. Le total d'une ligne est un produit
  # calculé, jamais une saisie.
  #
  # Epic #1014 (ISC-847, Phase 3) — déplacé de `Conceptio::QuoteLinesController`
  # sous le projet : garde par appartenance au projet (ISC-844).
  class QuoteLinesController < DesignBaseController
    def create
      return unless ensure_editor!(@design.id)
      quote_recording = @design.recordings.active.where(recordable_type: "Quote").find(params[:quote_id])
      return refuse_locked(@design, quote_recording) unless quote_recording.recordable.editable?

      position = quote_recording.children.active.where(recordable_type: "QuoteLine").count
      Recording.compose!(
        bucket: @design, creator: Current.user, parent: quote_recording,
        recordable: QuoteLine.new(description: params[:description].to_s, quantity: params[:quantity].presence || 1,
                                  unit: params[:unit].presence, unit_price_cents: cents(params[:unit_price]),
                                  position: position),
        title: params[:description].to_s
      )
      redirect_to project_quote_path(@design, quote_recording), status: :see_other
    rescue ActiveRecord::RecordInvalid
      redirect_to project_quote_path(@design, quote_recording),
                  alert: t("conceptio.quotes.line_invalid"), status: :see_other
    end

    def update
      return unless ensure_editor!(@design.id)
      recording = @design.recordings.active.where(recordable_type: "QuoteLine").find(params[:id])
      line = recording.recordable

      line.reviser!(params.permit(:description, :quantity, :unit, :unit_price))

      respond_to do |format|
        format.json { render json: totals_for(line.quote) }
        format.html { redirect_to project_quote_path(@design, recording.parent), status: :see_other }
      end
    end

    def destroy
      return unless ensure_editor!(@design.id)
      recording = @design.recordings.active.where(recordable_type: "QuoteLine").find(params[:id])
      parent = recording.parent
      return refuse_locked(@design, parent) unless parent.recordable.editable?

      recording.trash!
      redirect_to project_quote_path(@design, parent), status: :see_other
    end

    private

    # Le pendant contrôleur de `Quote#editable?` pour les deux gestes que la
    # validation du modèle ne couvre pas (créer, retirer). La règle est portée par
    # le modèle ; ceci ne fait que la rendre lisible à l'écran.
    def refuse_locked(design, quote_recording)
      redirect_to project_quote_path(design, quote_recording),
                  alert: t("conceptio.quotes.locked_hint"), status: :see_other
    end

    def cents(value) = QuoteLine.cents(value)

    # L'autosave rend les totaux DÉJÀ FORMATÉS : l'argent ne se met pas en forme
    # dans le navigateur (séparateurs, devise, arrondis — trois façons de mentir).
    def totals_for(quote)
      {
        subtotal: helpers.number_to_currency(quote.subtotal_cents / 100.0),
        vat: helpers.number_to_currency(quote.vat_cents / 100.0),
        total: helpers.number_to_currency(quote.total_cents / 100.0)
      }
    end
  end
end
