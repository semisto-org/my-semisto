module Academio
  # Semisto Experience (2026-10-07) — le CALENDRIER des créneaux ouverts aux
  # formateurs (Academy › Experience). Grant-gated (interface_key academio) et
  # hub-scopé via `current_hub.experience_slots` (ISC-204).
  #
  # La coordination ouvre une date par mois au jardin-forêt pédagogique ; les
  # formateurs y proposeront une activité (étape suivante du cadrage).
  class ExperienceSlotsController < InterfaceController
    self.interface_key = "academio"

    def index
      @types = experience_types
      @year = (params[:year].presence || default_year).to_i
      @slots = current_hub.experience_slots.in_year(@year).chronological
                          .includes(:training_location, :training_type, :project).to_a
      @proposal_counts = current_hub.experience_proposals.where(status: "submitted", experience_slot_id: @slots.map(&:id))
                                    .group(:experience_slot_id).count
      @years = slot_years
      @slot = new_slot
      @locations = locations
    end

    def create
      @slot = current_hub.experience_slots.new(slot_params)
      if @slot.save
        redirect_to academio_experience_slots_path(year: @slot.date.year),
                    notice: t("flash.experience_slots.created", date: l(@slot.date, format: :long))
      else
        redirect_to academio_experience_slots_path, alert: @slot.errors.full_messages.to_sentence
      end
    end

    # Ouvre d'un geste les deuxièmes samedis à venir de l'année, sur le modèle
    # du formulaire d'ouverture (type, lieu, heures).
    def second_saturdays
      year = params[:year].presence&.to_i || Date.current.year
      created = ExperienceSlot.open_second_saturdays!(hub: current_hub, year: year, template: new_slot)
      redirect_to academio_experience_slots_path(year: year),
                  notice: t("flash.experience_slots.second_saturdays", count: created.size, year: year)
    rescue ActiveRecord::RecordInvalid => e
      redirect_to academio_experience_slots_path(year: year), alert: e.record.errors.full_messages.to_sentence
    end

    def edit
      @slot = current_hub.experience_slots.find(params[:id])
      @types = experience_types
      @locations = locations
      @proposals = @slot.experience_proposals.includes(experience_trainer: :contact).order(:created_at)
    end

    def update
      @slot = current_hub.experience_slots.find(params[:id])
      if @slot.update(slot_params)
        redirect_to academio_experience_slots_path(year: @slot.date.year),
                    notice: t("flash.experience_slots.updated", date: l(@slot.date, format: :long))
      else
        redirect_to edit_academio_experience_slot_path(@slot), alert: @slot.errors.full_messages.to_sentence
      end
    end

    def destroy
      slot = current_hub.experience_slots.find(params[:id])
      # Une date qui a reçu des propositions ne se supprime pas : on la ferme.
      return redirect_to(edit_academio_experience_slot_path(slot), alert: t("academio.experience.has_proposals")) unless slot.destroy

      redirect_to academio_experience_slots_path(year: slot.date.year),
                  notice: t("flash.experience_slots.deleted", date: l(slot.date, format: :long))
    end

    private

    def experience_types = current_hub.training_types.where(experience: true).order(:name)
    def locations = current_hub.training_locations.order(:name)

    # L'année montrée d'office : celle de la prochaine date ouverte, sinon l'année en cours.
    def default_year
      current_hub.experience_slots.upcoming.minimum(:date)&.year || Date.current.year
    end

    def slot_years
      years = current_hub.experience_slots.pluck(Arel.sql("DISTINCT EXTRACT(YEAR FROM date)::int"))
      (years + [ Date.current.year, Date.current.year + 1, @year ]).uniq.sort
    end

    # Le formulaire de création reprend le lieu, les heures et le type de la
    # dernière date ouverte : on ouvre souvent douze dates d'affilée au même endroit.
    # Le lieu d'office est les Jardins d'ici, et la date proposée le prochain
    # deuxième samedi libre (test du 2026-10-12).
    def new_slot
      last = current_hub.experience_slots.order(:created_at).last
      current_hub.experience_slots.new(
        training_type_id: last&.training_type_id || experience_types.first&.id,
        training_location_id: ExperienceSlot.default_location(current_hub)&.id || last&.training_location_id,
        start_time: last&.start_time || "09:30", end_time: last&.end_time || "15:30",
        date: next_free_second_saturday
      )
    end

    def next_free_second_saturday
      taken = current_hub.experience_slots.upcoming.pluck(:date).to_set
      month = Date.current.beginning_of_month
      24.times do
        date = ExperienceSlot.second_saturday(month.year, month.month)
        return date if ExperienceSlot.openable?(date) && !taken.include?(date)

        month = month.next_month
      end
      nil
    end

    def slot_params
      params.require(:experience_slot).permit(*ExperienceSlot::EDITABLE_ATTRIBUTES)
    end
  end
end
