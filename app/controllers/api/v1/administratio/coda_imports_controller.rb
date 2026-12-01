module Api
  module V1
    module Administratio
      # Audit comptable (priorité 7) — l'import CODA, mêmes gestes que l'écran :
      # l'historique, un import, importer un extrait (fichier multipart `file` ou
      # texte `content`, `dry_run=true` pour l'aperçu sans rien écrire), défaire.
      class CodaImportsController < BaseController
        rescue_from CodaImport::Refused do |e|
          render_error("coda_refused", :unprocessable_content, message: e.message)
        end

        # GET /administratio/coda_imports[?cash_account_id=]
        def index
          scope = current_hub.coda_imports.recent
          scope = scope.where(cash_account_id: params[:cash_account_id]) if params[:cash_account_id].present?
          render json: CodaImportResource.new(scope.limit(200)).serialize
        end

        def show
          import = current_hub.coda_imports.find(params[:id])
          render json: CodaImportResource.new(import, params: { detail: true }).serialize
        end

        # POST /administratio/coda_imports { cash_account_id, file | content, filename, dry_run }
        def create
          account = current_hub.cash_accounts.where(kind: "bank").find(params.require(:cash_account_id))
          content = params[:content].presence || params[:file]&.read
          return render_error("param_missing", :bad_request, param: "file") if content.blank?

          filename = params[:filename].presence || params[:file]&.original_filename
          if ActiveModel::Type::Boolean.new.cast(params[:dry_run])
            render json: { preview: preview(CodaImport.plan(account, content)) }
          else
            import = CodaImport.import!(cash_account: account, text: content, filename: filename, user: Current.user)
            render json: CodaImportResource.new(import, params: { detail: true }).serialize, status: :created
          end
        end

        # DELETE /administratio/coda_imports/{id} — défaire l'import.
        def destroy
          import = current_hub.coda_imports.find(params[:id])
          import.undo!
          render json: CodaImportResource.new(import, params: { detail: true }).serialize
        end

        private

        def preview(plan)
          st = plan.statement
          {
            iban: st.iban, old_balance_on: st.old_balance_on, old_balance_cents: st.old_balance_cents,
            new_balance_on: st.new_balance_on, new_balance_cents: st.new_balance_cents,
            create_count: plan.count(:create), adopt_count: plan.count(:adopt), skip_count: plan.count(:skip),
            ignored_count: plan.ignored_count,
            movements: plan.steps.map do |step|
              m = step.movement
              { action: step.action.to_s, ignored: step.ignored ? true : false, adopted_transaction_id: step.transaction&.id,
                entry_date: m.entry_date, value_date: m.value_date, amount_cents: m.amount_cents,
                counterpart: m.counterparty_name.to_s, counterparty_account: m.counterparty_account, memo: m.memo }
            end
          }
        end
      end
    end
  end
end
