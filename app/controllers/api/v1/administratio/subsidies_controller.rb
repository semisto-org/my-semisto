module Api
  module V1
    module Administratio
      # Audit comptable (priorité 6, partie 2) — les subsides, mêmes gestes que
      # l'écran Subsides : lire, enregistrer une décision, la corriger, la
      # supprimer (les pièces restent), relier ou détacher tranches et dépenses.
      class SubsidiesController < BaseController
        before_action :set_subsidy, except: %i[index create]

        # GET /administratio/subsidies[?structure_id=&status=]
        def index
          scope = current_hub.subsidies.includes(:revenues, :expenses, :funder).ordered
          scope = scope.where(structure_id: params[:structure_id]) if params[:structure_id].present?
          scope = scope.where(status: params[:status]) if params[:status].present?
          render json: SubsidyResource.new(scope).serialize
        end

        def show = render json: SubsidyResource.new(@subsidy).serialize

        def create
          subsidy = current_hub.subsidies.create!(subsidy_params)
          render json: SubsidyResource.new(subsidy).serialize, status: :created
        end

        def update
          @subsidy.update!(subsidy_params)
          render json: SubsidyResource.new(@subsidy).serialize
        end

        def destroy
          @subsidy.destroy!
          head :no_content
        end

        # POST /administratio/subsidies/{id}/link { revenue_ids: [], expense_ids: [] }
        def link
          records(:revenue_ids).each { |record| record.update!(subsidy: @subsidy) }
          records(:expense_ids).each { |record| record.update!(subsidy: @subsidy) }
          render json: SubsidyResource.new(@subsidy.reload).serialize
        end

        # POST /administratio/subsidies/{id}/unlink { revenue_ids: [], expense_ids: [] }
        def unlink
          records(:revenue_ids, linked: true).each { |record| record.update!(subsidy: nil) }
          records(:expense_ids, linked: true).each { |record| record.update!(subsidy: nil) }
          render json: SubsidyResource.new(@subsidy.reload).serialize
        end

        private

        def set_subsidy = @subsidy = current_hub.subsidies.find(params[:id])

        def records(key, linked: false)
          ids = Array(params[key]).compact_blank
          return [] if ids.empty?
          scope = key == :revenue_ids ? current_hub.revenues : current_hub.expenses
          found = scope.where(id: ids, subsidy_id: linked ? @subsidy.id : [ nil, @subsidy.id ]).to_a
          raise ActiveRecord::RecordNotFound if found.size != ids.uniq.size
          found
        end

        def subsidy_params
          params.permit(:structure_id, :funder_id, :funder_name, :title, :reference, :project_id, :pole_id, :status,
                        :granted_cents, :decided_on, :period_starts_on, :period_ends_on, :report_due_on, :reported_on, :notes)
        end
      end
    end
  end
end
