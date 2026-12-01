module Api
  module V1
    module Administratio
      # L'ÉCHÉANCIER ADMINISTRATIF (2026-10-29), mêmes gestes que l'écran
      # « Échéancier » : lire les obligations d'une structure pour un exercice
      # (état déduit des données ou posé à la main), poser « fait » ou « sans
      # objet », ajouter une échéance propre, retirer un état posé.
      class DeadlinesController < BaseController
        before_action :set_deadline, only: %i[update destroy]

        # GET /administratio/deadlines?structure_id=&year=
        def index
          structure = params[:structure_id].present? ? current_hub.structures.find(params[:structure_id]) : ::Structure.default_for(current_hub)
          year = params[:year].to_i
          year = Date.current.year unless year.between?(2001, 2199)
          calendar = ::AdministrativeCalendar.new(structure, year)
          render json: {
            structure_id: structure.id, year: year, vat_liable: calendar.vat_liable?,
            counts: calendar.counts, excluded_keys: calendar.excluded_keys,
            deadlines: calendar.items.map { |item| serialize(item) }
          }
        end

        # POST /administratio/deadlines — l'état d'une obligation du catalogue
        # (repris s'il existe déjà), ou une échéance propre (`key` = custom).
        def create
          structure = current_hub.structures.find(params.require(:structure_id))
          attrs = deadline_params
          deadline = if attrs[:key] == ::AdministrativeDeadline::CUSTOM
                       current_hub.administrative_deadlines.new(structure: structure, status: "todo")
          else
                       current_hub.administrative_deadlines.find_or_initialize_by(
                         structure: structure, key: attrs[:key], year: attrs[:year].to_i, period: attrs[:period].to_s
                       )
          end
          deadline.assign_attributes(attrs)
          deadline.done_by = Current.user if deadline.status == "done"
          created = deadline.new_record?
          deadline.save!
          render json: row(deadline), status: (created ? :created : :ok)
        end

        def update
          @deadline.assign_attributes(deadline_params.except(:key, :year, :period))
          @deadline.done_by = Current.user if @deadline.status_changed? && @deadline.status == "done"
          @deadline.save!
          render json: row(@deadline)
        end

        def destroy
          @deadline.destroy!
          head :no_content
        end

        private

        def set_deadline = @deadline = current_hub.administrative_deadlines.find(params[:id])

        def deadline_params
          params.permit(:key, :year, :period, :status, :done_on, :notes, :title, :due_on).to_h.symbolize_keys
        end

        def serialize(item)
          {
            key: item.key, period: item.period, title: item.title, detail: item.detail, hint: item.hint.presence,
            due_on: item.due_on&.iso8601, state: item.state.to_s, source: item.source&.to_s,
            done_on: item.done_on&.iso8601, done_by: item.done_by&.full_name,
            deadline_id: item.record&.id
          }
        end

        def row(deadline)
          deadline.as_json(only: %i[id structure_id key year period status title notes])
                  .merge("done_on" => deadline.done_on&.iso8601, "due_on" => deadline.due_on&.iso8601,
                         "done_by" => deadline.done_by&.full_name)
        end
      end
    end
  end
end
