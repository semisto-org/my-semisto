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
      return redirige_vers_react # le calendrier est en React (`/app/academy/experience`)

      calendrier = ::Academio::ExperienceCalendrier.new(hub: current_hub, annee: params[:year])
      @types = calendrier.types
      @year = calendrier.annee
      @slots = calendrier.dates
      @proposal_counts = calendrier.propositions
      @years = calendrier.annees
      @slot = calendrier.modele
      @locations = calendrier.lieux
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
      return redirige_vers_react(id: @slot.id) # la page d'une date est en React (`/app/academy/experience/:id`)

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

    def new_slot = ::Academio::ExperienceCalendrier.new(hub: current_hub).modele

    def slot_params
      params.require(:experience_slot).permit(*ExperienceSlot::EDITABLE_ATTRIBUTES)
    end
  end
end
