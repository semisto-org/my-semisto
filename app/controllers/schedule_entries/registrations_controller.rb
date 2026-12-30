module ScheduleEntries
  # 2026-11-27 (Michael) — les inscriptions d'un événement, côté équipe.
  #   index   — LE POINTAGE du jour J, pensé pour le téléphone (une grande
  #             case par personne), et l'export CSV (`.csv`).
  #   check_in — pointer présent·e, excusé·e ou absent·e (valeur VOULUE, jamais une
  #             bascule aveugle : un double tap ne défait pas le geste).
  #   thank   — le message de remerciement aux présent·es et excusé·es, une fois.
  #   destroy — désinscrire (la trace reste, l'adresse se libère), comme le
  #             lien de désinscription de l'e-mail.
  class RegistrationsController < ApplicationController
    include RedirigeEvenementVersReact

    before_action :require_hub
    before_action :set_form

    # Le pointage est en React (`/app/events/:id/registrations`) : la page v1 y redirige, après la garde
    # d'écriture du projet et l'existence du formulaire (`set_form`). Le CSV reste servi.
    def index
      return if request.format.html? && redirige_evenement_vers_react(@recording)

      @registrations = @form.active_registrations.order(:last_name, :first_name, :id).to_a
      respond_to do |format|
        format.html
        format.csv do
          send_data EventRegistrationsCsv.new(@form).to_s, type: "text/csv; charset=utf-8",
                    filename: "inscriptions-#{@recording.title.parameterize.presence || 'evenement'}.csv"
        end
      end
    end

    def check_in
      @registration = @form.active_registrations.find(params[:id])
      status = params[:status].presence ||
               (ActiveModel::Type::Boolean.new.cast(params[:present]) ? "present" : "absent")
      return head :unprocessable_entity unless EventRegistration::ATTENDANCES.include?(status)

      @registration.set_attendance!(status)
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to schedule_entry_registrations_path(@recording) }
      end
    end

    def thank
      subject = params[:subject].to_s.strip
      body = params[:body].to_s.strip
      if subject.blank? || body.blank?
        return redirect_to schedule_entry_registrations_path(@recording, anchor: "remercier"),
                           alert: t("flash.event_registrations.thanks_missing")
      end

      targets = @form.registrations.to_thank.to_a
      targets.each { |reg| EventRegistrationMailer.thank_you(reg, subject: subject, body: body).deliver_later }
      redirect_to schedule_entry_registrations_path(@recording),
                  notice: t("flash.event_registrations.thanked", count: targets.size)
    end

    def destroy
      registration = @form.registrations.find(params[:id])
      registration.cancel!
      redirect_to schedule_entry_path(@recording, anchor: "inscriptions"),
                  notice: t("flash.event_registrations.cancelled", name: registration.full_name)
    end

    private

    def set_form
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      # Les inscrit·es et le formulaire sont à qui ÉCRIT dans le projet : un
      # simple lecteur (projet ouvert en lecture, ISC-1071) reçoit 404.
      raise ActiveRecord::RecordNotFound unless @recording.bucket.writable_by?(Current.user)
      @entry = @recording.recordable
      @form = @entry.registration_form or raise ActiveRecord::RecordNotFound
    end
  end
end
