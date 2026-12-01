module Api
  module V1
    module Academio
      # Semisto Experience (2026-10-07) — les CRÉNEAUX ouverts aux formateurs,
      # jumeaux de `::Academio::ExperienceSlotsController`. Même garde (grant
      # `academio`), mêmes champs (`ExperienceSlot::EDITABLE_ATTRIBUTES`).
      class ExperienceSlotsController < BaseController
        def index
          slots = Current.hub.experience_slots.chronological.includes(:training_location)
          slots = slots.in_year(params[:year].to_i) if params[:year].present?
          render json: { experience_slots: slots.map { |s| serialize(s) } }
        end

        def create
          slot = Current.hub.experience_slots.create!(slot_params)
          render json: { experience_slot: serialize(slot) }, status: :created
        end

        # Ouvre les deuxièmes samedis à venir de `year` qui n'ont pas de date,
        # sur le modèle des champs envoyés (type, lieu, heures).
        def second_saturdays
          template = Current.hub.experience_slots.new(slot_params.slice(:training_type_id, :training_location_id, :start_time, :end_time))
          template.training_type_id ||= Current.hub.training_types.where(experience: true).order(:name).first&.id
          template.training_location_id ||= ExperienceSlot.default_location(Current.hub)&.id
          template.start_time = "09:30" if template.start_time.blank?
          template.end_time = "15:30" if template.end_time.blank?
          year = params[:year].presence&.to_i || Date.current.year
          slots = ExperienceSlot.open_second_saturdays!(hub: Current.hub, year: year, template: template)
          render json: { experience_slots: slots.map { |s| serialize(s) } }, status: :created
        end

        def update
          slot = find_slot
          slot.update!(slot_params)
          render json: { experience_slot: serialize(slot) }
        end

        def destroy
          return head(:no_content) if find_slot.destroy

          render_error("experience_slot_has_proposals", :conflict)
        end

        private

        def find_slot = Current.hub.experience_slots.find(params[:id])

        def slot_params = params.permit(*ExperienceSlot::EDITABLE_ATTRIBUTES)

        def serialize(slot)
          {
            id: slot.id, training_type_id: slot.training_type_id,
            training_location_id: slot.training_location_id,
            training_location_name: slot.training_location&.name,
            date: slot.date, start_time: slot.start_time, end_time: slot.end_time,
            theme: slot.theme, notes: slot.notes, proposals_deadline: slot.proposals_deadline,
            status: slot.status, state: slot.state, project_id: slot.project_id
          }
        end
      end
    end
  end
end
