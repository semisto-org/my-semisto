module Api
  module V1
    # v2 (A24) : les Réglages d'Administratif, pour les écrans React
    # `/app/administration/structures`, `/categories`, `/coda` et `/journal`,
    # jumeaux des écrans v1 `Administratio::StructuresController`,
    # `FinanceCategoriesController` et `CodaImportsController`, et du journal
    # des pièces de l'API (`administratio/journal`).
    #
    #   GET    /my/administration/structures                  les structures du hub
    #   POST   /my/administration/structures                  en ajouter une
    #   PATCH  /my/administration/structures/:id              la modifier
    #   DELETE /my/administration/structures/:id              la supprimer (sans pièce)
    #   GET    /my/administration/categories                  le référentiel
    #   POST   /my/administration/categories                  ajouter (ou adopter un libellé hors liste)
    #   PATCH  /my/administration/categories/:id              renommer, changer de côté, archiver, réactiver
    #   DELETE /my/administration/categories/:id              supprimer (replace_with : qui reçoit les pièces)
    #   PATCH  /my/administration/categories/:id/move     monter ou descendre
    #   POST   /my/administration/categories/attach        un libellé hors liste rejoint une catégorie
    #   GET    /my/administration/coda                        comptes bancaires et imports
    #   GET    /my/administration/coda/:id                    un import
    #   POST   /my/administration/coda/preview                 l'aperçu d'un extrait (rien n'est écrit)
    #   POST   /my/administration/coda                        l'importer
    #   DELETE /my/administration/coda/:id                    le défaire
    #   GET    /my/administration/journal                     le journal des pièces
    #
    # LA GARDE EST CELLE DE LA v1 : le scope `administratio` croisé avec le grant
    # du hub. Tout se cherche dans le hub courant (404 sinon). L'extrait CODA est
    # le texte du fichier déposé, envoyé par l'écran : aucun appel sortant.
    class MyAdministrationSettingsController < Administratio::BaseController
      include ::Administratio::ScreenV2

      STRUCTURE_FIELDS = %i[name enterprise_number vat_regime default address email phone iban website terms_url
                            next_invoice_number recommand_company_id].freeze
      # Un extrait CODA pèse quelques Ko ; au-delà, ce n'en est pas un.
      CODA_MAX = 2.megabytes
      DIRECTIONS = %w[up down].freeze

      rescue_from CodaImport::Refused do |e|
        render_error("coda_refused", :unprocessable_content, messages: [ e.message ])
      end

      # ── Structures ───────────────────────────────────────────────────────

      def structures
        render json: { administration_structures: screen.merge(view.structures(current_hub)) }
      end

      def create_structure
        s = current_hub.structures.new(structure_params.slice(:name, :enterprise_number, :vat_regime))
        s.position = current_hub.structures.count
        return refusal(s) unless s.save
        render json: { structure_id: s.id, message: I18n.t("flash.administratio_structures.created") }, status: :created
      end

      def edit_structure
        s = current_hub.structures.find(params[:id])
        return refusal(s) unless s.update(structure_params)
        render json: { structure_id: s.id, message: I18n.t("flash.administratio_structures.updated") }
      end

      def delete_structure
        s = current_hub.structures.find(params[:id])
        return render_error("undeletable", :unprocessable_content, messages: s.errors.full_messages) unless s.destroy
        render json: { message: I18n.t("flash.administratio_structures.deleted") }
      rescue ActiveRecord::InvalidForeignKey
        # Un lien que la garde du modèle ne connaît pas encore : on refuse
        # proprement plutôt qu'en 500.
        render_error("undeletable", :unprocessable_content, messages: [ I18n.t("administratif_reglages.structures.liee") ])
      end

      # ── Catégories ───────────────────────────────────────────────────────

      def categories
        render json: { administration_categories: screen.merge(view.categories(current_hub)) }
      end

      def create_category
        c = current_hub.add_finance_category!(label: params[:label].to_s, kind: params[:kind].presence || "both")
        render json: { category_id: c.id, message: I18n.t("flash.finance_categories.added") },
               status: :created
      rescue ActiveRecord::RecordInvalid => e
        refusal(e.record)
      end

      def edit_category
        c = category
        attrs = params.permit(:label, :kind, :enabled).to_h
        outcome = c.modify!(attrs)
        key = attrs.key?("enabled") && !attrs.key?("label") ? (c.enabled? ? "restored" : "archived") : "updated"
        render json: { message: view.category_message(outcome, key) }
      rescue ActiveRecord::RecordInvalid => e
        refusal(e.record)
      end

      def delete_category
        c = category
        replacement = current_hub.finance_categories.find(params[:replace_with]) if params[:replace_with].present?
        outcome = c.remove!(replacement: replacement)
        render json: { result: outcome.result.to_s, message: view.category_message(outcome, outcome.result.to_s) }
      rescue ActiveRecord::RecordInvalid => e
        refusal(e.record)
      end

      def move_category
        c = category
        direction = params[:direction].to_s
        return render_error("invalid", :unprocessable_content, messages: [ I18n.t("administratif_reglages.categories.sens_inconnu") ]) unless DIRECTIONS.include?(direction)
        moved = c.move!(direction)
        key = moved ? "deplacee_#{direction}" : "au_bout"
        render json: { moved: moved, message: I18n.t("administratif_reglages.categories.#{key}", label: c.label) }
      end

      def attach_label
        target = current_hub.finance_categories.find(params.require(:into))
        source = params.require(:from).to_s.strip
        # Seul un libellé HORS LISTE se rattache : un libellé automatique reste
        # celui de son module, et une catégorie de la liste se supprime avec
        # une remplaçante (DELETE), pas par ce chemin.
        if FinanceCategory.system_label?(source) || current_hub.finance_categories.where("LOWER(TRIM(label)) = ?", source.downcase).exists?
          return render_error("invalid", :unprocessable_content, messages: [ I18n.t("administratif_reglages.categories.pas_hors_liste", label: source) ])
        end
        outcome = FinanceCategory.reassign_records!(current_hub, from: source, to: target.label)
        render json: { message: view.category_message(outcome, "merged", label: target.label) }
      end

      # ── Import CODA ──────────────────────────────────────────────────────

      def coda
        render json: { administration_coda: screen.merge(view.coda(current_hub)) }
      end

      def coda_import
        render json: { import: view.import_record(current_hub.coda_imports.includes(:cash_account, :imported_by).find(params[:id])) }
      end

      def coda_preview
        account, text = excerpt
        return unless account

        render json: { preview: view.preview(CodaImport.plan(account, text), account) }
      end

      def run_coda_import
        account, text = excerpt
        return unless account

        import = CodaImport.import!(cash_account: account, text: text, filename: params[:filename].to_s, user: Current.user)
        render json: { import_id: import.id, message: I18n.t("administratio.coda_imports.created", count: import.created_count) }, status: :created
      end

      def coda_undo
        current_hub.coda_imports.find(params[:id]).undo!
        render json: { message: I18n.t("administratio.coda_imports.undone") }
      end

      # ── Journal des pièces ───────────────────────────────────────────────

      def journal
        render json: { administration_journal: screen.merge(view.journal(current_hub, Current.user, params)) }
      end

      private

      def view = ::Administratio::SettingsView

      def screen = framed(requested_structure, requested_fiscal_year)

      def category = current_hub.finance_categories.find(params[:id])

      def structure_params
        attrs = params.permit(*STRUCTURE_FIELDS).to_h.symbolize_keys
        %i[name enterprise_number address email phone iban website terms_url recommand_company_id].each do |k|
          attrs[k] = attrs[k].to_s.strip if attrs.key?(k)
        end
        attrs
      end

      # Le compte bancaire du hub et le texte de l'extrait, ou la réponse d'erreur.
      def excerpt
        account = view.bank_accounts(current_hub).find(params.require(:cash_account_id))
        text = params[:content].to_s
        if text.blank?
          render_error("no_file", :unprocessable_content, messages: [ I18n.t("administratio.coda_imports.err.no_file") ])
          return nil
        end
        if text.bytesize > CODA_MAX
          render_error("too_large", :unprocessable_content, messages: [ "Ce fichier est trop lourd pour un extrait CODA (2 Mo au plus)." ])
          return nil
        end
        [ account, CodaImport.text_from(text) ]
      end

      def refusal(record)
        render_error("invalid", :unprocessable_content, messages: record.errors.full_messages,
                                                        fields: record.errors.to_hash(true).transform_keys(&:to_s))
      end
    end
  end
end
