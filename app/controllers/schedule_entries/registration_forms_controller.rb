module ScheduleEntries
  # 2026-11-27 (Michael) — le formulaire d'inscription PUBLIQUE d'un événement :
  # l'ouvrir (création à la demande), le configurer (titre, descriptif, champs
  # personnalisés, page de remerciement) et l'ouvrir ou le fermer au public.
  # Qui voit l'événement peut s'en occuper, comme pour « Modifier ».
  class RegistrationFormsController < ApplicationController
    include RedirigeEvenementVersReact

    before_action :require_hub
    before_action :set_entry

    def create
      form = @entry.registration_form || @entry.create_registration_form!(enabled: true)
      form.update!(enabled: true) unless form.enabled?
      redirect_to helpers.event_registration_form_editor_path(@recording),
                  notice: t("flash.event_registration_forms.opened")
    end

    # L'éditeur est en React (`/app/events/:id/registration-form`) : la page v1 y redirige, après la garde
    # d'écriture du projet (`set_entry`). Le formulaire absent s'y ouvre de même (valeurs par défaut).
    def edit
      return if redirige_evenement_vers_react(@recording)

      @form = @entry.registration_form || @entry.build_registration_form(enabled: true)
    end

    def update
      @form = @entry.registration_form || @entry.build_registration_form

      # La bascule seule (bouton « Fermer / Rouvrir les inscriptions »).
      if params[:enabled].present? && params[:event_registration_form].blank?
        wanted = ActiveModel::Type::Boolean.new.cast(params[:enabled])
        @form.update!(enabled: wanted)
        return redirect_to schedule_entry_path(@recording, anchor: "inscriptions"),
                           notice: t(wanted ? "flash.event_registration_forms.opened" : "flash.event_registration_forms.closed")
      end

      attrs = params.require(:event_registration_form)
                    .permit(:title, :description, :enabled, :phone_requirement, :submit_label,
                            :thank_you_title, :thank_you_message, :practical_info)
      @form.assign_attributes(attrs)
      @form.assign_fields(params.dig(:event_registration_form, :fields) || {})
      if @form.save
        redirect_to schedule_entry_path(@recording, anchor: "inscriptions"),
                    notice: t("flash.event_registration_forms.saved")
      else
        flash.now[:alert] = @form.errors.full_messages.to_sentence
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      # Les inscrit·es et le formulaire sont à qui ÉCRIT dans le projet : un
      # simple lecteur (projet ouvert en lecture, ISC-1071) reçoit 404.
      raise ActiveRecord::RecordNotFound unless @recording.bucket.writable_by?(Current.user)
      @entry = @recording.recordable
    end
  end
end
