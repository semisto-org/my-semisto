module Api
  module V1
    module Administratio
      # Recettes du hub courant (argent entrant) — miroir d'ExpensesController.
      # Ouvre la correction de données à l'API (mandat autonomie 2026-07-22) :
      # création/édition avec lignes multi-taux, contribution ASBL, rattachements
      # contact/pôle/projet. Montants en cents ; TVA/TTC recalculés par le modèle
      # (les lignes font foi dès qu'il y en a).
      class RevenuesController < BaseController
        MAX_LIMIT = 200
        DEFAULT_LIMIT = 100

        before_action :reject_foreign_references!, only: %i[create update]

        def index
          scope = current_hub.revenues
            .with_status(params[:status])
            .search(params[:q].presence)
            .recent
            .includes(:contact, :pole, :lines, :allocations, :rich_text_notes)
          scope = scope.for_period(period_range) if period_range

          render json: RevenueResource.new(scope.offset(offset).limit(limit)).serialize
        end

        def show
          render json: RevenueResource.new(find_revenue).serialize
        end

        def create
          documents = piece_documents_param
          revenue = current_hub.revenues.new(revenue_params)
          documents.each { |file| revenue.documents.attach(file) }
          revenue.save!
          render json: RevenueResource.new(revenue).serialize, status: :created
        end

        def update
          revenue = find_revenue
          documents = piece_documents_param
          revenue.update!(revenue_params)
          documents.each { |file| revenue.documents.attach(file) }
          render json: RevenueResource.new(revenue).serialize
        end

        # DELETE /administratio/revenues/:id — parité interface ↔ API (2026-10-05) :
        # même geste que l'écran (`destroy!`).
        def destroy
          # Audit comptable 2026-10-20 — même garde que l'écran : 422 si la pièce est
          # rapprochée, motif (`reason`) exigé si elle est numérotée.
          revenue = find_revenue
          revenue.deletion_reason = params[:reason]
          revenue.destroy!
          head :no_content
        rescue ActiveRecord::RecordNotDestroyed => e
          render_error("undeletable", :unprocessable_content, messages: e.record.errors.full_messages)
        end

        # DELETE /administratio/revenues/:id/documents/:attachment_id — #389 : retirer
        # UNE pièce jointe sans toucher aux autres. L'id vient de `documents[].id`.
        def remove_document
          revenue = find_revenue
          revenue.remove_document!(params[:attachment_id]) # conservé + journalisé (audit 2026-10-20)
          render json: RevenueResource.new(revenue.reload).serialize
        end

        private

        def find_revenue = current_hub.revenues.find(params[:id])

        def period_range
          return nil if params[:from].blank? && params[:to].blank?
          from = params[:from].present? ? Date.parse(params[:from]) : Date.new(2000, 1, 1)
          to   = params[:to].present?   ? Date.parse(params[:to])   : Date.current
          from..to
        rescue ArgumentError
          nil
        end

        def limit
          return DEFAULT_LIMIT if params[:limit].blank?
          params[:limit].to_i.clamp(1, MAX_LIMIT)
        end

        # Pagination par décalage, comme /recordings : itérer offset += limit
        # jusqu'à une page plus courte que limit.
        def offset = [ params[:offset].to_i, 0 ].max

        # Isolation stricte (ISC-204) : aucune FK vers un autre hub.
        def reject_foreign_references!
          foreign = {
            contact_id: current_hub.contacts,
            pole_id: current_hub.poles,
            structure_id: current_hub.structures,
            project_id: current_hub.projects
          }.filter_map do |param, relation|
            id = params[param]
            param if id.present? && !relation.exists?(id: id)
          end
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

        def revenue_params
          with_vat_mode params.permit(
            :name, :category, :legal_rubric, :status, :payment_method, :vat_rate,
            :date, :received_at, :amount_excl_vat_cents, :total_incl_vat_cents, :vat_included, :contribution_cents,
            :structure_id, :contact_id, :pole_id, :project_id, :notes,
            lines_attributes: %i[id label amount_excl_vat_cents total_incl_vat_cents vat_rate _destroy],
            # Parité 2026-10-05 — la ventilation multi-projets du formulaire. Le
            # projet est gardé dans le hub par le modèle (RevenueAllocation).
            allocations_attributes: %i[id project_id amount_cents amount_euros note _destroy]
          )
        end
      end
    end
  end
end
