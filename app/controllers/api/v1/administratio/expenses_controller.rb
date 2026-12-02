module Api
  module V1
    module Administratio
      # Dépenses du hub courant (argent sortant). Surface d'écriture de l'import
      # automatisé des factures fournisseurs (Peppol/Billit) : la routine pose un
      # `external_ref` (« billit:{OrderID} ») et le relit ici pour rester idempotente.
      #
      # Les totaux ne se posent PAS depuis le client : `Expense#compute_totals` dérive
      # TVA et TTC du HT et du taux (ISC-222). Le justificatif s'attache en multipart
      # (`document`, mono — compat) ou (`documents[]`, multi — #389) sur le POST
      # comme sur le PATCH, ou par le `signed_id` d'un envoi direct (2026-10-22).
      # Tous s'ajoutent à la même collection.
      #
      # Parité interface ↔ API (2026-10-05) : ce que le formulaire Administratio
      # permet, l'API le permet — multi-pôles (`pole_ids`), lignes multi-taux et
      # ventilation par projet en attributs imbriqués, suppression de la pièce, et
      # retrait d'UN justificatif. Mêmes gestes de modèle que l'écran.
      class ExpensesController < BaseController
        MAX_LIMIT = 200
        DEFAULT_LIMIT = 100

        before_action :reject_foreign_references!, only: %i[create update]

        def index
          scope = current_hub.expenses
            .with_status(params[:status])
            .with_external_ref(params[:external_ref])
            .invoiced_from(params[:from])
            .invoiced_until(params[:to])
            .recent
            .includes(:supplier_contact, :pole, :rich_text_notes).with_attached_documents

          render json: ExpenseResource.new(scope.offset(offset).limit(limit)).serialize
        end

        def show
          render json: ExpenseResource.new(find_expense).serialize
        end

        def create
          documents = piece_documents_param
          expense = current_hub.expenses.new(expense_params)
          documents.each { |file| expense.documents.attach(file) }
          expense.save!
          render json: ExpenseResource.new(expense).serialize, status: :created
        end

        def update
          expense = find_expense
          documents = piece_documents_param
          expense.update!(expense_params)
          documents.each { |file| expense.documents.attach(file) }
          render json: ExpenseResource.new(expense).serialize
        end

        # DELETE /administratio/expenses/:id — même geste que l'écran (`destroy!`).
        def destroy
          # Audit comptable 2026-10-20 — même garde que l'écran : 422 si la pièce est
          # rapprochée, motif (`reason`) exigé si elle est numérotée.
          expense = find_expense
          expense.deletion_reason = params[:reason]
          expense.destroy!
          head :no_content
        rescue ActiveRecord::RecordNotDestroyed => e
          render_error(fiscal_year_closed?(e.record) ? "fiscal_year_closed" : "undeletable", :unprocessable_content,
                       messages: e.record.errors.full_messages)
        end

        # DELETE /administratio/expenses/:id/documents/:attachment_id — #389 : retirer
        # UNE pièce jointe sans toucher aux autres. L'id vient de `documents[].id`.
        def remove_document
          expense = find_expense
          expense.remove_document!(params[:attachment_id]) # conservé + journalisé (audit 2026-10-20)
          render json: ExpenseResource.new(expense.reload).serialize
        end

        private

        def find_expense = current_hub.expenses.find(params[:id])

        def limit
          return DEFAULT_LIMIT if params[:limit].blank?
          params[:limit].to_i.clamp(1, MAX_LIMIT)
        end

        # Pagination par décalage, comme /recordings : itérer offset += limit
        # jusqu'à une page plus courte que limit.
        def offset = [ params[:offset].to_i, 0 ].max

        # Isolation stricte (ISC-204) : une FK fournie par le client ne doit jamais
        # pointer une ligne d'un autre hub. On refuse en 422 plutôt que de laisser
        # `belongs_to` accepter un id étranger. `pole_ids` (multi-pôles) suit la
        # même règle, id par id ; la ventilation (`allocations_attributes`) est
        # gardée par le modèle (`ExpenseAllocation#project_in_expense_hub`).
        def reject_foreign_references!
          foreign = {
            supplier_contact_id: current_hub.contacts,
            pole_id: current_hub.poles,
            structure_id: current_hub.structures,
            project_id: current_hub.projects
          }.filter_map do |param, relation|
            id = params[param]
            param if id.present? && !relation.exists?(id: id)
          end
          pole_ids = Array(params[:pole_ids]).compact_blank.map(&:to_s).uniq
          foreign << :pole_ids if pole_ids.any? && current_hub.poles.where(id: pole_ids).count != pole_ids.size
          return if foreign.empty?

          render_error("invalid", :unprocessable_content,
                       messages: foreign.map { |param| "#{param} introuvable dans ce hub" })
        end

        # Arrondi TVA (2026-10-20) — qui fait foi, du HT ou du TTC. `vat_included`
        # explicite prime ; sinon un TTC envoyé seul fait foi (la TVA s'en déduit,
        # le TTC reste au cent près) et un HT envoyé seul aussi.
        def with_vat_mode(attrs)
          return attrs if params.key?(:vat_included)
          if params.key?(:total_incl_vat_cents) && !params.key?(:amount_excl_vat_cents)
            attrs.merge(vat_included: true)
          elsif params.key?(:amount_excl_vat_cents)
            attrs.merge(vat_included: false)
          else
            attrs
          end
        end

        def expense_params
          with_vat_mode params.permit(
            :name, :supplier, :supplier_contact_id, :expense_type, :status, :payment_type,
            :invoice_date, :payment_date, :billing_zone, :vat_rate, :amount_excl_vat_cents, :total_incl_vat_cents, :vat_included,
            :structure_id, :pole_id, :project_id, :category, :paid_by, :reimbursed, :notes, :external_ref, :eu_vat_rate, :supply_nature,
            pole_ids: [],
            lines_attributes: %i[id label amount_excl_vat_cents total_incl_vat_cents amount_euros vat_rate _destroy],
            allocations_attributes: %i[id project_id amount_cents amount_euros note _destroy]
          )
        end
      end
    end
  end
end
